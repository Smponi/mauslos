import Foundation
import Observation

// MARK: - MouselessStatusModel

/// Observable status shared by the status item, the menu bar popover and Settings → General (ADR 0012).
/// `AppDelegate` owns it and feeds the runtime state; permission stage changes arrive through `PermissionFlow`, which
/// is
/// itself observable, so open views update in place — nothing is rebuilt when the state changes.
@Observable
final class MouselessStatusModel {
    // MARK: - Lifecycle

    init(runtimeState: MouselessRuntimeState = .disabled, permissionFlow: PermissionFlow? = nil) {
        self.runtimeState = runtimeState
        self.permissionFlow = permissionFlow
    }

    // MARK: - Internal

    var runtimeState: MouselessRuntimeState

    /// Read inside `status`, so observation also tracks `PermissionFlow.stage`. Set once the runtime exists.
    var permissionFlow: PermissionFlow?
    /// Pause/resume (or retry a failed pause). Set by `AppDelegate`.
    @ObservationIgnored var onToggle: () -> Void = {}
    /// Opens the setup guide at the permission step (access missing).
    @ObservationIgnored var onShowSetup: () -> Void = {}
    /// Opens the setup guide from the start.
    @ObservationIgnored var onShowSetupGuide: () -> Void = {}

    var status: MenuBarStatus {
        let stage = permissionFlow?.stage
        return MenuBarStatus(
            runtimeState: runtimeState,
            needsPermission: stage == .needsAccessibility || stage == .eventTapUnavailable
        )
    }

    /// The switch: turning it on without access opens setup instead of failing silently.
    func setEnabled(_ enabled: Bool) {
        let status = status
        guard status.isToggleEnabled, enabled != status.isSwitchOn else {
            return
        }
        if status.showsSetupInsteadOfToggle {
            onShowSetup()
        } else {
            onToggle()
        }
    }
}
