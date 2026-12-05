import AppKit
@testable import mouseless
import XCTest

/// Opt-in: the Action panel against the real window server — key focus, AppKit's own undo notifications, the general
/// pasteboard. Results depend on the desktop (unlocked screen, no other window grabbing focus, a display), so these
/// never run in the gate. Hermetic coverage of the same logic: `ActionOverlayWindowTests`, `ActionStreamingTests`.
///
/// ```bash
/// TEST_RUNNER_MOUSELESS_INTEGRATION_FOCUS=1 xcodebuild test -scheme mouseless -destination 'platform=macOS' \
///   CODE_SIGNING_ALLOWED=NO -only-testing:mouselessTests/ActionPanelFocusIntegrationTests
/// ```
@MainActor
final class ActionPanelFocusIntegrationTests: XCTestCase {
    // MARK: - Internal

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard ProcessInfo.processInfo.environment["MOUSELESS_INTEGRATION_FOCUS"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_MOUSELESS_INTEGRATION_FOCUS=1 (needs an unlocked desktop)")
        }
    }

    func testPanelTakesKeyFocusWithoutActivatingApplication() throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        window.show()
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertTrue(window.firstResponder is NSTextView)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier, targetPID)
    }

    func testLiveDesktopModeOpensKeyPanel() async throws {
        let controller = ActionModeController(settings: MockSettings(), workspace: ManualActivationWorkspace())
        controller.activate()
        defer { controller.shutdown() }
        let window = try XCTUnwrap(controller.overlayWindow)
        XCTAssertTrue(NSApp.keyWindow === window)
        await controller.drain()
    }

    func testAnotherKeyWindowCancelsMode() throws {
        let controller = ActionModeController(settings: MockSettings(), workspace: ManualActivationWorkspace())
        controller.activate()
        defer { controller.shutdown() }
        let panel = try XCTUnwrap(controller.overlayWindow)
        XCTAssertTrue(panel.isKeyWindow)
        let other = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered,
            defer: false
        )
        other.isReleasedWhenClosed = false
        defer { other.close() }
        other.makeKeyAndOrderFront(nil)
        XCTAssertFalse(controller.isActive)
    }

    func testNativeUndoRedoUpdatesQuery() throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Search", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(try window.performKeyEquivalent(with: key("z", code: 6, flags: .command, window: window)))
        XCTAssertEqual(editor.string, "")
        XCTAssertEqual(controller.query, "")
        XCTAssertTrue(try window.performKeyEquivalent(with: key(
            "z",
            code: 6,
            flags: [.command, .shift],
            window: window
        )))
        XCTAssertEqual(controller.query, "Search")
    }

    /// Uses the general pasteboard; restores its items afterwards (lazily provided data is lost).
    func testNativeClipboardCommandsUseGeneralPasteboard() throws {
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
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Open settings", replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        XCTAssertTrue(try window.performKeyEquivalent(with: key("c", code: 8, flags: .command, window: window)))
        XCTAssertEqual(pasteboard.string(forType: .string), "Open")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("x", code: 7, flags: .command, window: window)))
        XCTAssertEqual(controller.query, " settings")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("v", code: 9, flags: .command, window: window)))
        XCTAssertEqual(controller.query, "Open settings")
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
}
