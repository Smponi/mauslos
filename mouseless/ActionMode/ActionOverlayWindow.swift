import Cocoa
import SwiftUI

// MARK: - Action Overlay Window

final class ActionOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init(controller: ActionModeController) {
        self.controller = controller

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
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        // Native NSWindow shadow adds a dark hairline around borderless windows on macOS 26.
        // Keep depth via the SwiftUI shadow in ActionOverlayView instead.
        hasShadow = false

        // CRITICAL: Must accept mouse events for TextField
        ignoresMouseEvents = false

        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: ActionOverlayView(controller: controller))
        contentView = hostingView
    }

    // MARK: - Internal

    /// Required for text field focus
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    func show() {
        orderFrontRegardless()
        makeKey() // Essential for TextField to receive keyboard input
    }

    func dismiss() {
        alphaValue = 0
        contentView = NSView() // Break SwiftUI retain cycles
        orderOut(nil)
        close()
    }

    // MARK: - Private

    private weak var controller: ActionModeController?
}
