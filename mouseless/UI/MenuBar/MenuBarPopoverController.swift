import AppKit
import SwiftUI

// MARK: - MenuBarPopoverController

/// Owns the status-item popover (ADR 0012).
/// - The SwiftUI hierarchy exists only while the popover is shown: built on open, released in `popoverDidClose`, so a
///   closed popover observes nothing and costs nothing.
/// - While open it is never rebuilt; `MouselessStatusModel` updates it in place.
/// - Size follows the content (`sizingOptions = .preferredContentSize`); the popover animates height changes, e.g.
///   when a notice card is dismissed.
/// - Opening activates Mouseless so the popover takes keyboard focus; closing hands focus back to the app that had it,
///   unless the popover opened one of Mouseless's own windows.
final class MenuBarPopoverController: NSObject, NSPopoverDelegate {
    // MARK: - Lifecycle

    /// `activatesApp: false` keeps focus where it is (tests).
    init(model: MouselessStatusModel, actions: MenuBarActions, activatesApp: Bool = true) {
        self.model = model
        self.actions = actions
        self.activatesApp = activatesApp
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    // MARK: - Internal

    var isShown: Bool {
        popover.isShown
    }

    /// The popover's current size; follows the content.
    var contentSize: NSSize {
        popover.contentSize
    }

    /// The live hosting controller while shown, nil when closed.
    var hostingController: NSViewController? {
        popover.contentViewController
    }

    func toggle(relativeTo button: NSView) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            show(relativeTo: button)
        }
    }

    func close() {
        popover.performClose(nil)
    }

    func popoverDidClose(_: Notification) {
        popover.contentViewController = nil
        if activatesApp, !handedFocusToWindow, NSApp.isActive {
            previousApp?.activate()
        }
        previousApp = nil
        handedFocusToWindow = false
    }

    // MARK: - Private

    private let popover = NSPopover()
    private let model: MouselessStatusModel
    private let actions: MenuBarActions
    private let activatesApp: Bool
    private var previousApp: NSRunningApplication?
    private var handedFocusToWindow = false

    /// Commands that open a Mouseless window keep Mouseless active instead of returning focus.
    private var wrappedActions: MenuBarActions {
        MenuBarActions(
            openSettings: { [weak self] in
                self?.handedFocusToWindow = true
                self?.close()
                self?.actions.openSettings()
            },
            showSetup: { [weak self] in
                self?.handedFocusToWindow = true
                self?.close()
                self?.actions.showSetup()
            },
            grantAccess: { [weak self] in
                self?.handedFocusToWindow = true
                self?.close()
                self?.actions.grantAccess()
            },
            quit: { [weak self] in
                self?.actions.quit()
            }
        )
    }

    private func show(relativeTo button: NSView) {
        let interval = UIInstrumentation.begin(.popover)
        let hosting = InstrumentedHostingController(rootView: MenuBarView(model: model, actions: wrappedActions))
        hosting.sizingOptions = .preferredContentSize
        hosting.openInterval = interval
        popover.contentViewController = hosting

        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost?.processIdentifier == NSRunningApplication.current.processIdentifier ? nil : frontmost
        handedFocusToWindow = false
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if activatesApp {
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
