import AppKit
import SwiftUI

// MARK: - ActionSearchField

/// AppKit owns selection, editing, undo and input-method composition. Only palette commands leave the editor.
struct ActionSearchField: NSViewRepresentable {
    final class Coordinator: NSObject, NSTextFieldDelegate {
        // MARK: - Lifecycle

        init(controller: ActionModeController) {
            self.controller = controller
        }

        // MARK: - Internal

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else {
                return
            }
            controller.updateQuery(field.stringValue)
        }

        func control(_: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            // Candidate navigation, confirmation and cancellation belong to the input method first.
            guard !textView.hasMarkedText() else {
                return false
            }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    controller.executeSelectedContextMenu()
                } else {
                    controller.executeSelected()
                }
            case #selector(NSResponder.insertLineBreak(_:)):
                controller.executeSelectedContextMenu()
            case #selector(NSResponder.moveUp(_:)),
                 #selector(NSResponder.insertBacktab(_:)):
                controller.selectPrevious()
            case #selector(NSResponder.moveDown(_:)),
                 #selector(NSResponder.insertTab(_:)):
                controller.selectNext()
            case #selector(NSResponder.cancelOperation(_:)):
                controller.cancel()
            default:
                return false
            }
            return true
        }

        // MARK: - Private

        private let controller: ActionModeController
    }

    let controller: ActionModeController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = ActionSearchTextField()
        field.delegate = context.coordinator
        field.stringValue = controller.query
        field.placeholderString = "Search actions…"
        field.setAccessibilityLabel("Search actions")
        field.isEditable = true
        field.isSelectable = true
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.textColor = .labelColor
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context _: Context) {
        // Assigning the value during an edit would reset selection or destroy marked text.
        guard field.currentEditor() == nil, field.stringValue != controller.query else {
            return
        }
        field.stringValue = controller.query
    }
}

// MARK: - ActionSearchTextField

private final class ActionSearchTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.initialFirstResponder = self
    }
}
