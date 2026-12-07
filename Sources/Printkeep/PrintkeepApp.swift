import AppKit
import PrintkeepCore
import SwiftUI

@main
struct PrintkeepApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(model: model)
        }

        Window("Welcome to Printkeep", id: WelcomeView.windowID) {
            WelcomeView(model: model)
        }
        .windowResizability(.contentSize)
        .noWindowRestoration()
    }
}

extension Scene {
    /// Keeps macOS from reopening the welcome window at launch. macOS 14 has no such modifier, so
    /// there the window can reopen if it was left open when Printkeep quit.
    func noWindowRestoration() -> some Scene {
        if #available(macOS 15, *) {
            return restorationBehavior(.disabled)
        } else {
            return self
        }
    }
}

/// The menu bar icon. It's drawn at launch, so it also opens the welcome window on first run
/// (a menu bar app has no other view on screen to do that from).
struct MenuBarIcon: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.busy ? "printer.dotmatrix.fill" : (model.paused ? "pause.circle" : "printer.dotmatrix"))
            .task { if !model.setupDone { openWindow(id: WelcomeView.windowID) } }
    }
}

struct MenuContent: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.status)
        if !model.setupDone {
            Button("Finish Setup…") { openWindow(id: WelcomeView.windowID) }
        }
        if !model.hasFolderAccess {
            Button("Grant Access in System Settings…") { model.openPrivacySettings() }
            Button("Check Again") { model.restartWatcher() }
        }
        Text(model.aiDescription)
            .task { await model.refreshAIStatus() }

        Divider()

        if model.recent.isEmpty {
            Text("No imports yet")
        } else {
            Section("Recent imports") {
                ForEach(model.recent) { r in
                    Button("\(r.name)  —  \(r.category)\(r.duplicate ? " (duplicate)" : "")") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: r.path)])
                    }
                }
                Button("Clear List") { model.clearRecent() }
            }
        }

        Divider()

        Button("Open 3D Prints Library") {
            try? FileManager.default.createDirectory(at: model.libraryURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(model.libraryURL)
        }
        Button("Sort .3mf Files Already in \(model.watchURL.lastPathComponent)") { model.sortExisting() }
        Toggle("Pause Watching", isOn: $model.paused)

        Divider()

        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",")
        Button("Setup Guide…") { openWindow(id: WelcomeView.windowID) }
        if model.updater.isAvailable {
            Button("Check for Updates…") { model.updater.checkForUpdates() }
        }
        Button("Quit Printkeep") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel
    @AppStorage(SettingsKey.libraryPath) private var libraryPath = ""
    @AppStorage(SettingsKey.watchPath) private var watchPath = ""
    @AppStorage(SettingsKey.openAfter) private var openAfter = OpenAfterSorting.always.rawValue
    @AppStorage(SettingsKey.provider) private var provider = AIProvider.automatic.rawValue
    @AppStorage(SettingsKey.claudeModel) private var claudeModel = ""
    @AppStorage(SettingsKey.ollamaModel) private var ollamaModel = ""
    @AppStorage(SettingsKey.ollamaURL) private var ollamaURL = ""
    @AppStorage(SettingsKey.bambuPath) private var bambuPath = ""
    @State private var apiKey = Keychain.read() ?? ""
    @State private var keySaveFailed = false
    @State private var launchAtLogin = false
    @State private var autoUpdate = false

    var body: some View {
        TabView {
            Form {
                Section("Folders") {
                    FolderRow(title: "Library", path: $libraryPath)
                    FolderRow(title: "Watch for downloads in", path: $watchPath)
                        .onChange(of: watchPath) { model.restartWatcher() }
                }
                Section("Bambu Studio") {
                    Picker("After sorting a file", selection: $openAfter) {
                        ForEach(OpenAfterSorting.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    if openAfter == OpenAfterSorting.ask.rawValue {
                        Text("You'll get a notification with an Open button. Clicking the notification opens the file too.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    FolderRow(title: "App", path: $bambuPath, chooseApp: true)
                }
                Section {
                    Toggle("Launch Printkeep at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, on in model.launchAtLogin = on }
                    if model.updater.isAvailable {
                        Toggle("Check for updates automatically", isOn: $autoUpdate)
                            .onChange(of: autoUpdate) { _, on in model.updater.automaticallyChecks = on }
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gear") }

            Form {
                Section {
                    Picker("Categorize with", selection: $provider) {
                        ForEach(AIProvider.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    Text("Automatic tries each AI in order and uses the first one that works. If none work, the file goes to Uncategorized.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Claude") {
                    SecureField("Anthropic API key", text: $apiKey)
                        .onChange(of: apiKey) { keySaveFailed = !Keychain.save(apiKey) }
                    if keySaveFailed {
                        Text("Couldn't save the key to the Keychain.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    TextField("Model", text: $claudeModel)
                    Text("Sent to Anthropic: the model's title, designer, description and print profile name, and the names of your library's category folders. The file itself is never sent.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Ollama (local backup)") {
                    if let models = model.ollamaModels {
                        Picker("Model", selection: $ollamaModel) {
                            ForEach(Array(Set(models + [ollamaModel])).sorted(), id: \.self) { Text($0).tag($0) }
                        }
                        if !model.ollamaReady {
                            Text("\(ollamaModel) isn't installed. Run: ollama pull \(ollamaModel)")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    } else {
                        TextField("Model", text: $ollamaModel)
                        Text("Ollama isn't running at \(ollamaURL). Open the Ollama app to use it.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    TextField("Server", text: $ollamaURL)
                    Text("Bigger models are more accurate but use more memory and take longer to load for the first file.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .task(id: ollamaURL) { await model.refreshAIStatus() }
            .tabItem { Label("AI", systemImage: "sparkles") }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.log.enumerated()), id: \.offset) { i, line in
                            Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                .onAppear { proxy.scrollTo(model.log.count - 1) }
            }
            .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
        }
        .frame(width: 540, height: 520)
        .onAppear {
            launchAtLogin = model.launchAtLogin
            autoUpdate = model.updater.automaticallyChecks
            NSApp.activate()
        }
    }
}

struct FolderRow: View {
    let title: String
    @Binding var path: String
    var chooseApp = false

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = !chooseApp
                    panel.canChooseFiles = chooseApp
                    panel.canCreateDirectories = !chooseApp
                    if chooseApp { panel.allowedContentTypes = [.application] }
                    panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent()
                    if panel.runModal() == .OK, let url = panel.url { path = url.path }
                }
            }
        }
    }
}
