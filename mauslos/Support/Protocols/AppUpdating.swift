import Foundation

/// App updates as the menu and Settings see them (ADR 0014). `SparkleAppUpdater` is the only real one; it exists only
/// in builds that carry an update key, so `nil` means "this build does not update itself".
protocol AppUpdating: AnyObject {
    /// False while a check or an update session is already running.
    var canCheckForUpdates: Bool { get }
    /// Daily background check; Sparkle asks once (second launch) before turning it on.
    var automaticallyChecksForUpdates: Bool { get set }
    /// User-initiated check with Sparkle's own progress and result UI.
    func checkForUpdates()
}
