import AppKit
import Sparkle

// MARK: - SparkleAppUpdater

/// Sparkle-backed updates (ADR 0014): EdDSA-signed appcast from GitHub Releases (`SUFeedURL`, `SUPublicEDKey` in
/// Info.plist, filled from `Configs/Updates.xcconfig`). Created by `AppDelegate` only — never in the test host — and
/// only when the build carries both keys, so local builds without a key never contact the network.
final class SparkleAppUpdater: AppUpdating {
    // MARK: - Lifecycle

    init?(bundle: Bundle = .main) {
        guard Self.isConfigured(info: bundle.infoDictionary ?? [:]) else {
            logInfo(.settings, "Updates off: build has no Sparkle feed or key")
            return nil
        }
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }

    // MARK: - Internal

    var canCheckForUpdates: Bool {
        controller.updater.canCheckForUpdates
    }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Both keys present and expanded: an unset build setting leaves an empty string, never a `$(…)` literal, but a
    /// hand-edited plist could.
    nonisolated static func isConfigured(info: [String: Any]) -> Bool {
        guard let feed = info["SUFeedURL"] as? String,
              let key = info["SUPublicEDKey"] as? String
        else {
            return false
        }
        return [feed, key].allSatisfy { !$0.isEmpty && !$0.contains("$(") }
            && URL(string: feed)?.scheme == "https"
    }

    func checkForUpdates() {
        // A menu bar app is not active; bring Sparkle's window to the front.
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    // MARK: - Private

    private let controller: SPUStandardUpdaterController
}
