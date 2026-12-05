import Foundation

/// Watches a folder for new, fully downloaded .3mf files.
///
/// Browsers write to a temporary name (.crdownload, .download, .part) and rename at the end,
/// which changes the folder and wakes us. A file is handed over only once its size has stopped
/// changing and it opens as a complete zip.
///
/// All mutable state is only touched on `queue`.
public final class DownloadWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable (URL) async -> Void

    public let folder: URL
    private let handler: Handler
    private let queue = DispatchQueue(label: "PrintSorter.DownloadWatcher")
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    /// Files present when watching started, or already handed over: never handled (again).
    private var ignored: Set<String> = []
    private var pending: Set<String> = []
    private let settleInterval: TimeInterval
    private var paused = false

    /// While paused nothing is handed over. Files that arrive while paused are left alone,
    /// like files that were there before watching started ("Sort Existing" picks them up).
    public var isPaused: Bool {
        get { queue.sync { paused } }
        // Synchronous, so a file that arrives right after resuming is never swept into the ignore list.
        // (Nothing on `queue` ever waits on the caller, so this can't deadlock.)
        set {
            queue.sync { [self] in
                if paused && !newValue { ignored.formUnion(currentCandidates().map(\.path)) }
                paused = newValue
            }
        }
    }

    public init(folder: URL, settleInterval: TimeInterval = 1.0, handler: @escaping Handler) {
        self.folder = folder
        self.settleInterval = settleInterval
        self.handler = handler
    }

    deinit { stop() }

    public static func isCandidate(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return url.pathExtension.lowercased() == "3mf" && !name.hasPrefix(".")
    }

    public func start() throws {
        stop()
        fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: folder.path]) }
        queue.sync { ignored = Set(currentCandidates().map(\.path)) }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: queue)
        src.setEventHandler { [weak self] in self?.scan() }
        src.setCancelHandler { [fd] in close(fd) }
        source = src
        fd = -1
        src.resume()
    }

    public func stop() {
        source?.cancel()
        source = nil
        if fd >= 0 { close(fd); fd = -1 }
    }

    /// The .3mf files in the folder right now.
    public func currentCandidates() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.filter(Self.isCandidate)
    }

    private func scan() {
        guard !paused else { return }
        let present = Set(currentCandidates().map(\.path))
        ignored.formIntersection(present) // forget files that are gone, so a re-download is noticed
        for path in present where !ignored.contains(path) && !pending.contains(path) {
            pending.insert(path)
            waitUntilSettled(URL(fileURLWithPath: path), lastSize: -1, stableCount: 0)
        }
    }

    private func waitUntilSettled(_ url: URL, lastSize: Int64, stableCount: Int) {
        queue.asyncAfter(deadline: .now() + settleInterval) { [weak self] in
            guard let self else { return }
            guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value else {
                self.pending.remove(url.path) // vanished
                return
            }
            let stable = size == lastSize && size > 0 ? stableCount + 1 : 0
            if self.paused || self.ignored.contains(url.path) {
                // Paused (or paused and resumed) while this file was settling: leave it alone.
                self.pending.remove(url.path)
                self.ignored.insert(url.path)
            } else if stable >= 2 && ThreeMFReader.isCompleteArchive(url) {
                self.pending.remove(url.path)
                self.ignored.insert(url.path)
                let handler = self.handler
                Task { await handler(url) }
            } else if stable >= 60 {
                // Size unchanged for a minute but still not a valid zip: not a real 3MF, leave it alone.
                self.pending.remove(url.path)
                self.ignored.insert(url.path)
            } else {
                self.waitUntilSettled(url, lastSize: size, stableCount: stable)
            }
        }
    }
}
