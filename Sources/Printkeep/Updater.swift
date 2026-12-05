import Foundation
import Sparkle

/// Sparkle automatic updates. The feed is the `appcast.xml` attached to the latest GitHub release
/// (SUFeedURL in Info.plist); every update is checked against SUPublicEDKey before it's installed.
@MainActor
final class Updater: NSObject, SPUUpdaterDelegate {
    /// For testing a release before publishing it: `defaults write io.github.jdalbright.printkeep updateFeedURL <url>`.
    nonisolated static let feedOverrideKey = "updateFeedURL"

    private var controller: SPUStandardUpdaterController?

    override init() {
        super.init()
        // Sparkle needs a real app bundle; skip it under `swift run` and tests.
        guard Bundle.main.bundleIdentifier != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UserDefaults.standard.string(forKey: Self.feedOverrideKey)
    }
}
