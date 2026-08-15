import CoreGraphics
import Foundation

// MARK: - VIMModeControlling

/// Protocol for VIM mode control, enabling dependency injection and testing
protocol VIMModeControlling: AnyObject {
    /// Current VIM state
    var state: VIMState { get }

    /// Whether VIM mode is currently in Normal or Pending state
    var isActive: Bool { get }

    /// Delegate for state change notifications
    var delegate: VIMModeDelegate? { get set }

    /// Activate VIM mode controller (start listening)
    func activate()

    /// Deactivate VIM mode controller
    func deactivate()

    /// Wait for focus observation and AX work cancelled by deactivate().
    func drain() async

    /// Enter Normal mode
    func enterNormal()

    /// Enter Insert mode
    func enterInsert()

    /// Handle a key event, returns how to process it
    func handleKeyEvent(keyCode: UInt16, flags: CGEventFlags, isKeyDown: Bool) -> VIMEventResult

    /// Check if a bundle ID should auto-switch to Insert mode
    func shouldAutoInsert(bundleID: String) -> Bool

    /// Notify that an app became active (for auto-insert detection)
    func appDidActivate(bundleID: String)

    /// Check whether secure-focus trust requires Insert mode
    func checkSecureFieldFocus() -> Bool
}

// MARK: - VIMModeDelegate

/// Delegate protocol for VIM mode state changes
protocol VIMModeDelegate: AnyObject {
    /// Called when VIM state changes
    func vimModeDidChangeState(_ newState: VIMState)

    /// Called when VIM mode triggers hint mode
    func vimModeDidRequestHintMode()

    /// Called when VIM mode triggers grid mode
    func vimModeDidRequestGridMode()

    /// Called when VIM mode performs a movement
    func vimModeDidRequestMovement(_ vector: CGVector)

    /// Called when VIM mode performs an action
    func vimModeDidRequestAction(_ action: VIMAction)

    /// Called when leader sequence is updated (for indicator display)
    func vimModeDidUpdateLeaderSequence(_ keys: [UInt16])
}

// MARK: - Default Implementations

extension VIMModeDelegate {
    func vimModeDidUpdateLeaderSequence(_: [UInt16]) {}
}

extension VIMModeControlling {
    func drain() async {}
}
