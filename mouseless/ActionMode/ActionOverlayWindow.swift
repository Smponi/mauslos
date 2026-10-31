import Cocoa
import SwiftUI

// MARK: - ActionOverlayWindow

final class ActionOverlayWindow: NSPanel, NSWindowDelegate {
    // MARK: - Lifecycle

    /// Returns nil when no screen is attached (display reconfiguration, clamshell without external display).
    init?(
        controller: ActionModeController,
        screen candidate: NSScreen? = ScreenGeometry.activeScreen() ?? ScreenGeometry.primaryScreen()
    ) {
        // Centered overlay, not full screen
        let width: CGFloat = 580
        let height: CGFloat = 420
        guard let screen = candidate else {
            logWarn(.eventTap, "Action overlay not created: no screen available")
            return nil
        }
        self.controller = controller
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

        // Accept keyboard focus without activating Mouseless or changing the target application.
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = false

        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        delegate = self

        let hostingView = ActionHostingView(rootView: ActionOverlayView(controller: controller))
        contentView = hostingView
    }

    // MARK: - Internal

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func fieldEditor(_ create: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(create, for: object)
        // Enable before the first insertion; didBeginEditing arrives too late to register its undo.
        (editor as? NSTextView)?.allowsUndo = true
        return editor
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = firstResponder as? NSTextView, editor.isFieldEditor {
            // A menu-bar accessory has no visible Edit menu while another app is active.
            // Use standard AppKit menu actions, always targeting this panel's native editor.
            for item in editingMenu.items {
                switch item.action {
                case #selector(UndoManager.undo),
                     #selector(UndoManager.redo):
                    item.target = editor.undoManager
                default:
                    item.target = editor
                }
            }
            if editingMenu.performKeyEquivalent(with: event) {
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    func show() {
        contentView?.layoutSubtreeIfNeeded()
        makeKeyAndOrderFront(nil)
        makeFirstResponder(initialFirstResponder)
    }

    func dismiss() {
        delegate = nil
        alphaValue = 0
        contentView = NSView() // Break SwiftUI retain cycles
        orderOut(nil)
        close()
    }

    func windowDidResignKey(_: Notification) {
        controller?.cancel()
    }

    // MARK: - Private

    private weak var controller: ActionModeController?
    private let editingMenu: NSMenu = {
        let menu = NSMenu(title: "Edit")
        menu.addItem(withTitle: "Undo", action: #selector(UndoManager.undo), keyEquivalent: "z")
        let redo = menu.addItem(withTitle: "Redo", action: #selector(UndoManager.redo), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        return menu
    }()
}

// MARK: - ActionHostingView

private final class ActionHostingView: NSHostingView<ActionOverlayView> {
    /// A result click must work while Mouseless remains an inactive application.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}
