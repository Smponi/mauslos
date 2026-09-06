import Cocoa
import SwiftUI

// MARK: - ActionOverlayWindow

final class ActionOverlayWindow: NSPanel {
    // MARK: - Lifecycle

    init(controller: ActionModeController) {
        // Centered overlay, not full screen
        let width: CGFloat = 580
        let height: CGFloat = 420
        guard let screen = ScreenGeometry.activeScreen() ?? ScreenGeometry.primaryScreen() else {
            fatalError("No screen available")
        }
        // NSWindow uses bottom-left origin, so midY + offset moves UP
        let origin = CGPoint(
            x: screen.frame.midX - width / 2,
            y: screen.frame.midY - height / 2 + 100
        )

        super.init(
            contentRect: NSRect(origin: origin, size: CGSize(width: width, height: height)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        // Native NSWindow shadow adds a dark hairline around borderless windows on macOS 26.
        // Keep depth via the SwiftUI shadow in ActionOverlayView instead.
        hasShadow = false

        // Search input comes from the event tap; keep the target application focused.
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = false

        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let hostingView = ActionHostingView(rootView: ActionOverlayView(controller: controller))
        contentView = hostingView
    }

    // MARK: - Internal

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    func show() {
        orderFrontRegardless()
    }

    func dismiss() {
        alphaValue = 0
        contentView = NSView() // Break SwiftUI retain cycles
        orderOut(nil)
        close()
    }
}

// MARK: - ActionHostingView

private final class ActionHostingView: NSHostingView<ActionOverlayView> {
    /// A result click must work while Mouseless remains an inactive application.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}
