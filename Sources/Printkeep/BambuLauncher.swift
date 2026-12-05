import AppKit

enum BambuLauncher {
    /// Opens the file in Bambu Studio; falls back to the default app for .3mf if Bambu isn't found.
    @MainActor
    static func open(_ file: URL, appPath: String) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let app = URL(fileURLWithPath: appPath)
        if FileManager.default.fileExists(atPath: app.path) {
            _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: config)
        } else if let bundled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bambulab.bambu-studio") {
            _ = try await NSWorkspace.shared.open([file], withApplicationAt: bundled, configuration: config)
        } else if !NSWorkspace.shared.open(file) {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "Bambu Studio isn't installed and no app opens .3mf files"])
        }
    }
}
