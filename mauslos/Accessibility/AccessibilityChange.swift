import ApplicationServices

/// Content invalidates speculative discovery. Context changes also revoke an active interaction.
nonisolated enum AccessibilityChange: Equatable, Sendable {
    case content
    case context

    // MARK: - Lifecycle

    init(notification: CFString) {
        switch notification as String {
        case kAXLayoutChangedNotification,
             kAXValueChangedNotification,
             kAXSelectedChildrenChangedNotification,
             kAXFocusedUIElementChangedNotification,
             kAXUIElementDestroyedNotification:
            self = .content
        default:
            self = .context
        }
    }
}
