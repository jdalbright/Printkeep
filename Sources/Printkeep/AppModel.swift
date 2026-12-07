import AppKit
import Observation
import PrintkeepCore
import ServiceManagement
import UserNotifications

struct ImportRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var category: String
    var path: String
    var date: Date
    var duplicate: Bool
}

@MainActor @Observable
final class AppModel {
    private(set) var recent: [ImportRecord] = []
    private(set) var status = "Starting…"
    private(set) var busy = false
    private(set) var log: [String] = []
    /// False when macOS hasn't given us permission to list the watched folder.
    private(set) var hasFolderAccess = true

    var paused: Bool {
        didSet {
            UserDefaults.standard.set(paused, forKey: SettingsKey.paused)
            watcher?.isPaused = paused
            updateStatus()
        }
    }

    let updater = Updater()
    private var watcher: DownloadWatcher?
    /// Files are processed one at a time, in order. `organizeOnly` files come from "Sort … Already in
    /// Downloads": they're filed without opening them or a notification each.
    private var queue: [(url: URL, organizeOnly: Bool)] = []
    /// Files filed by the current "Sort … Already in Downloads" run, for one summary notification.
    private var organizedCount = 0

    private let recentKey = "recentImports"

    init() {
        Defaults.register()
        paused = UserDefaults.standard.bool(forKey: SettingsKey.paused)
        if let data = UserDefaults.standard.data(forKey: recentKey),
           let saved = try? JSONDecoder().decode([ImportRecord].self, from: data) {
            recent = saved
        }
        if Bundle.main.bundleIdentifier != nil {
            let center = UNUserNotificationCenter.current()
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            center.setNotificationCategories([UNNotificationCategory(
                identifier: Self.askCategory,
                actions: [UNNotificationAction(identifier: Self.openAction, title: "Open in Bambu Studio", options: [.foreground])],
                intentIdentifiers: [])])
            notificationHandler.onOpen = { [weak self] path in self?.openInSlicer(URL(fileURLWithPath: path)) }
            center.delegate = notificationHandler
        }
        append("Printkeep started")
        if setupDone { restartWatcher() } else { status = "Finish setup to start sorting" }
        Task { await refreshAIStatus() }
    }

    // MARK: settings accessors

    var libraryURL: URL { URL(fileURLWithPath: UserDefaults.standard.string(forKey: SettingsKey.libraryPath) ?? Defaults.library) }
    var watchURL: URL { URL(fileURLWithPath: UserDefaults.standard.string(forKey: SettingsKey.watchPath) ?? Defaults.watch) }

    /// Models installed in Ollama, or nil if Ollama isn't running. Refreshed by `refreshAIStatus()`.
    private(set) var ollamaModels: [String]?

    var ollamaModel: String { UserDefaults.standard.string(forKey: SettingsKey.ollamaModel) ?? Defaults.ollamaModel }
    var ollamaURL: String { UserDefaults.standard.string(forKey: SettingsKey.ollamaURL) ?? Defaults.ollamaURL }

    /// True when Ollama is running and has the chosen model.
    var ollamaReady: Bool { ollamaModels?.contains(where: { $0 == ollamaModel || $0 == ollamaModel + ":latest" }) == true }

    func refreshAIStatus() async {
        ollamaModels = await OllamaCategorizer.installedModels(baseURL: ollamaURL)
    }

    var aiDescription: String {
        let provider = AIProvider(rawValue: UserDefaults.standard.string(forKey: SettingsKey.provider) ?? "") ?? .automatic
        let hasKey = !(Keychain.read() ?? "").isEmpty
        let ollama = ollamaReady ? "Ollama \(ollamaModel)" : nil
        switch provider {
        case .off: return "AI off"
        case .ollama:
            if let ollama { return "AI: \(ollama)" }
            return ollamaModels == nil ? "AI: Ollama isn't running" : "AI: \(ollamaModel) not installed in Ollama"
        case .claude: return hasKey ? "AI: Claude" : "AI: Claude (no API key set)"
        case .automatic:
            let chain = [hasKey ? "Claude" : nil, ollama].compactMap { $0 }
            return chain.isEmpty ? "No AI set up: files go to Uncategorized" : "AI: " + chain.joined(separator: " → ")
        }
    }

    var setupDone: Bool { UserDefaults.standard.bool(forKey: SettingsKey.setupDone) }

    /// Called by the welcome window. Starting the watcher is what makes macOS ask for folder access.
    func finishSetup(launchAtLogin login: Bool) {
        UserDefaults.standard.set(true, forKey: SettingsKey.setupDone)
        launchAtLogin = login
        restartWatcher()
    }

    // MARK: watching

    func restartWatcher() {
        watcher?.stop()
        guard setupDone else { return }
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: watchURL.path)
            hasFolderAccess = true
        } catch {
            hasFolderAccess = false
            append("No permission to read \(watchURL.path): \(error.localizedDescription)")
        }
        let w = DownloadWatcher(folder: watchURL) { [weak self] url in
            await self?.enqueue(url)
        }
        w.isPaused = paused
        do {
            try w.start()
            watcher = w
        } catch {
            watcher = nil
            append("Can't watch \(watchURL.path): \(error.localizedDescription)")
        }
        updateStatus()
    }

    /// Sorts the .3mf files already sitting in the watched folder.
    func sortExisting() {
        let files = DownloadWatcher(folder: watchURL, handler: { _ in }).currentCandidates()
        if files.isEmpty { append("No .3mf files in \(watchURL.lastPathComponent)") }
        // Checking a whole archive can take a moment for big files, so do it off the main thread.
        Task {
            let complete = await Task.detached { files.filter(ThreeMFReader.isCompleteArchive) }.value
            for f in complete { enqueue(f, organizeOnly: true) }
        }
    }

    /// The file being processed right now, so it isn't queued a second time.
    private var current: URL?

    func enqueue(_ url: URL, organizeOnly: Bool = false) {
        guard url != current, !queue.contains(where: { $0.url == url }) else { return }
        queue.append((url, organizeOnly))
        // Claim the worker here, synchronously, so only one drain loop ever runs.
        if !busy {
            busy = true
            Task { await drain() }
        }
    }

    private func drain() async {
        while !queue.isEmpty {
            let (url, organizeOnly) = queue.removeFirst()
            current = url
            updateStatus(processing: url)
            await process(url, organizeOnly: organizeOnly)
            current = nil
        }
        if organizedCount > 0 {
            notify(title: "Sorted \(organizedCount) file\(organizedCount == 1 ? "" : "s")",
                   body: "From \(watchURL.lastPathComponent) into your library")
            organizedCount = 0
        }
        busy = false
        updateStatus()
    }

    private func process(_ url: URL, organizeOnly: Bool) async {
        let defaults = UserDefaults.standard
        let provider = AIProvider(rawValue: defaults.string(forKey: SettingsKey.provider) ?? "") ?? .automatic
        let chain = CategorizerChain.make(provider: provider, ollamaModel: ollamaModel, ollamaURL: ollamaURL,
                                          claudeKey: Keychain.read(),
                                          claudeModel: defaults.string(forKey: SettingsKey.claudeModel) ?? Defaults.claudeModel)
        let processor = Processor(organizer: LibraryOrganizer(root: libraryURL), chain: chain)
        do {
            let outcome = try await processor.process(url) { [weak self] msg in
                Task { @MainActor in self?.append(msg) }
            }
            if outcome.kind == .filed { setFolderIcon(outcome.folderURL) }
            if let warning = outcome.warning { append(warning) }
            let record = ImportRecord(name: outcome.name, category: outcome.category, path: outcome.fileURL.path,
                                      date: Date(), duplicate: outcome.kind == .duplicate)
            remember(record)
            append(outcome.kind == .duplicate
                   ? "Already in library: \(outcome.name)\(organizeOnly ? "" : ", opening the existing copy")"
                   : "Filed \(outcome.name) → \(outcome.category)")
            if organizeOnly {
                if outcome.kind == .filed { organizedCount += 1 }
                return
            }
            let title = outcome.kind == .duplicate ? "Already in your library" : "Filed in \(outcome.category)"
            switch OpenAfterSorting(rawValue: defaults.string(forKey: SettingsKey.openAfter) ?? "") ?? .never {
            case .always:
                notify(title: title, body: outcome.name)
                openInSlicer(outcome.fileURL)
            case .ask:
                await ask(title: title, name: outcome.name, file: outcome.fileURL)
            case .never:
                notify(title: title, body: outcome.name)
            }
        } catch {
            append("Couldn't sort \(url.lastPathComponent): \(error.localizedDescription)")
            notify(title: "Couldn't sort \(url.lastPathComponent)", body: error.localizedDescription)
        }
    }

    private func setFolderIcon(_ folder: URL) {
        let thumb = folder.appendingPathComponent("thumbnail.png")
        guard let image = NSImage(contentsOf: thumb) else { return }
        NSWorkspace.shared.setIcon(image, forFile: folder.path, options: [])
    }

    private func remember(_ record: ImportRecord) {
        recent.insert(record, at: 0)
        recent = Array(recent.prefix(10))
        if let data = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(data, forKey: recentKey) }
    }

    func clearRecent() {
        recent = []
        UserDefaults.standard.removeObject(forKey: recentKey)
    }

    // MARK: misc

    private func updateStatus(processing: URL? = nil) {
        if let processing { status = "Sorting \(processing.lastPathComponent)…" }
        else if !setupDone { status = "Finish setup to start sorting" }
        else if !hasFolderAccess { status = "Needs permission to read \(watchURL.lastPathComponent)" }
        else if watcher == nil { status = "Not watching (check Settings)" }
        else if paused { status = "Paused" }
        else { status = "Watching \(watchURL.lastPathComponent)" }
    }

    private func append(_ line: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        log.append("\(time)  \(line)")
        if log.count > 200 { log.removeFirst(log.count - 200) }
        NSLog("Printkeep: %@", line)
        Self.writeLogFile("\(Date().ISO8601Format())  \(line)\n")
    }

    static let logFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Printkeep.log")

    private static func writeLogFile(_ text: String) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: logFile.path) { fm.createFile(atPath: logFile.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: logFile) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data(text.utf8))
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
    }

    /// Opens a filed model in Bambu Studio (or the default app for .3mf).
    func openInSlicer(_ file: URL) {
        Task {
            do {
                try await BambuLauncher.open(file, appPath: UserDefaults.standard.string(forKey: SettingsKey.bambuPath) ?? Defaults.bambu)
            } catch {
                // The file is already filed; only opening it failed.
                append("Couldn't open \(file.lastPathComponent) in Bambu Studio: \(error.localizedDescription)")
            }
        }
    }

    nonisolated static let askCategory = "ask-open"
    nonisolated static let openAction = "open"
    private let notificationHandler = NotificationHandler()

    /// "Ask me first": a notification with an Open button. Clicking the notification itself also opens the file.
    /// If notifications are turned off for Printkeep, asks with a dialog instead so the question isn't lost.
    private func ask(title: String, name: String, file: URL) async {
        var allowed = false
        if Bundle.main.bundleIdentifier != nil {
            allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        }
        if allowed {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = "\(name)\nOpen it in Bambu Studio?"
            content.categoryIdentifier = Self.askCategory
            content.userInfo = ["path": file.path]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        } else {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = "\(name)\n\nOpen it in Bambu Studio?"
            alert.addButton(withTitle: "Open")
            alert.addButton(withTitle: "Not Now")
            if alert.runModal() == .alertFirstButtonReturn { openInSlicer(file) }
        }
    }

    private func notify(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // MARK: login item

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                append("Launch at login: \(error.localizedDescription)")
            }
        }
    }
}

/// Handles clicks on Printkeep's notifications.
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    /// Set once on the main actor at launch, before any notification can arrive.
    @MainActor var onOpen: ((String) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        guard content.categoryIdentifier == AppModel.askCategory,
              [AppModel.openAction, UNNotificationDefaultActionIdentifier].contains(response.actionIdentifier),
              let path = content.userInfo["path"] as? String else { return }
        await MainActor.run { onOpen?(path) }
    }

    /// Show banners even if Printkeep happens to be the active app (for example with Settings open).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
