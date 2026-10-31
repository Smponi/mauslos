import AppKit
@testable import mouseless
import XCTest

@MainActor
final class ActionOverlayWindowTests: XCTestCase {
    // MARK: - Internal

    func testMissingScreenEndsModeInsteadOfCrashing() {
        let controller = ActionModeController(settings: MockSettings())

        XCTAssertNil(ActionOverlayWindow(controller: controller, screen: nil))
    }

    func testSearchUsesNativeEditableTextField() throws {
        let controller = ActionModeController(settings: MockSettings())
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        window.contentView?.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(findTextField(in: window.contentView))
        XCTAssertTrue(field.isEditable)
        XCTAssertTrue(field.isSelectable)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("Open settings", replacementRange: NSRange(location: NSNotFound, length: 0))
        let selectAll = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        XCTAssertTrue(window.performKeyEquivalent(with: selectAll))
        XCTAssertEqual(editor.string, "Open settings")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 13))
        XCTAssertEqual(controller.query, "Open settings")
        editor.insertText("Find", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(controller.query, "Find")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.insertText("🔎 ", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(controller.query, "🔎 Find")
        editor.deleteBackward(nil)
        editor.deleteBackward(nil)
        XCTAssertEqual(controller.query, "Find")
    }

    func testNativeUndoRedoUpdatesQuery() throws {
        let controller = ActionModeController(settings: MockSettings())
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Search", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.allowsUndo)
        XCTAssertNotNil(editor.undoManager)
        XCTAssertEqual(editor.undoManager?.canUndo, true)
        XCTAssertTrue(try window.performKeyEquivalent(with: key("z", code: 6, flags: .command, window: window)))
        XCTAssertEqual(editor.string, "")
        XCTAssertEqual(controller.query, "")
        XCTAssertEqual(editor.undoManager?.canRedo, true)
        XCTAssertTrue(try window.performKeyEquivalent(with: key(
            "z",
            code: 6,
            flags: [.command, .shift],
            window: window
        )))
        XCTAssertEqual(controller.query, "Search")
    }

    func testMarkedTextAndSelectionSurviveResultUpdates() async throws {
        let controller = ActionModeController(settings: MockSettings())
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.setMarkedText(
            "にほん",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        controller.isLoading = false
        await Task.yield()
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.string, "にほん")
        editor.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(controller.query, "日本")
        editor.setSelectedRange(NSRange(location: 0, length: 1))
        controller.isLoading = true
        await Task.yield()
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 1))
    }

    func testNativeClipboardCommandsOperateOnSelection() throws {
        let pasteboard = NSPasteboard.general
        let savedItems = (pasteboard.pasteboardItems ?? []).map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
        defer {
            pasteboard.clearContents()
            pasteboard.writeObjects(savedItems)
        }
        let controller = ActionModeController(settings: MockSettings())
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Open settings", replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        XCTAssertTrue(try window.performKeyEquivalent(with: key("c", code: 8, flags: .command, window: window)))
        XCTAssertEqual(pasteboard.string(forType: .string), "Open")
        XCTAssertEqual(controller.query, "Open settings")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("x", code: 7, flags: .command, window: window)))
        XCTAssertEqual(controller.query, " settings")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("v", code: 9, flags: .command, window: window)))
        XCTAssertEqual(controller.query, "Open settings")
    }

    func testSearchOverlayTakesKeyboardFocusWithoutActivatingApplication() throws {
        let controller = ActionModeController(settings: MockSettings())
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        let baseWindow: NSWindow = window
        let panel = try XCTUnwrap(baseWindow as? NSPanel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertEqual(panel.contentView?.acceptsFirstMouse(for: nil), true)
        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        window.show()
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertTrue(window.firstResponder is NSTextView)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, targetPID)
    }

    // MARK: - Private

    private func key(_ text: String, code: UInt16, flags: NSEvent.ModifierFlags, window: NSWindow) throws -> NSEvent {
        let characters = flags.contains(.shift) ? text.uppercased() : text
        return try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    private func findTextField(in view: NSView?) -> NSTextField? {
        guard let view else {
            return nil
        }
        if let field = view as? NSTextField {
            return field
        }
        return view.subviews.lazy.compactMap { self.findTextField(in: $0) }.first
    }
}
