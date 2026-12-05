import AppKit
@testable import mouseless
import XCTest

// MARK: - ActionOverlayWindowTests

@MainActor
final class ActionOverlayWindowTests: XCTestCase {
    // MARK: - Internal

    func testMissingScreenEndsModeInsteadOfCrashing() {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)

        XCTAssertNil(ActionOverlayWindow(controller: controller, screenFrame: nil))
    }

    func testSearchUsesNativeEditableTextField() throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(makeWindow(controller))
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

    /// ⌘Z / ⇧⌘Z reach the panel's own editor although a menu-bar accessory has no Edit menu. The query following an
    /// undo needs real key focus (AppKit sends the change only then): `ActionPanelFocusIntegrationTests`.
    func testNativeUndoRedoRoutesToFieldEditor() throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(makeWindow(controller))
        defer { window.dismiss() }
        window.show()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Search", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.allowsUndo)
        XCTAssertEqual(controller.query, "Search")
        XCTAssertEqual(editor.undoManager?.canUndo, true)
        XCTAssertTrue(try window.performKeyEquivalent(with: key("z", code: 6, flags: .command, window: window)))
        XCTAssertEqual(editor.string, "")
        XCTAssertEqual(editor.undoManager?.canRedo, true)
        XCTAssertTrue(try window.performKeyEquivalent(with: key(
            "z",
            code: 6,
            flags: [.command, .shift],
            window: window
        )))
        XCTAssertEqual(editor.string, "Search")
    }

    func testMarkedTextAndSelectionSurviveResultUpdates() async throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(makeWindow(controller))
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

    /// ⌘C/⌘X/⌘V reach the editor and edit the query. A private pasteboard keeps the user's clipboard untouched; the
    /// general pasteboard round trip is in `ActionPanelFocusIntegrationTests`.
    func testNativeClipboardCommandsOperateOnSelection() throws {
        let editor = PrivatePasteboardFieldEditor()
        defer { editor.pasteboard.releaseGlobally() }
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(makeWindow(controller, fieldEditor: editor))
        defer { window.dismiss() }
        window.show()
        XCTAssertTrue(window.firstResponder === editor)
        editor.insertText("Open settings", replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        XCTAssertTrue(try window.performKeyEquivalent(with: key("c", code: 8, flags: .command, window: window)))
        XCTAssertEqual(editor.pasteboard.string(forType: .string), "Open")
        XCTAssertEqual(controller.query, "Open settings")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("x", code: 7, flags: .command, window: window)))
        XCTAssertEqual(controller.query, " settings")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("v", code: 9, flags: .command, window: window)))
        XCTAssertEqual(controller.query, "Open settings")
    }

    /// Configuration that lets the panel take keyboard focus without activating Mouseless. Whether the window server
    /// then grants focus is the desktop's business: `ActionPanelFocusIntegrationTests`.
    func testSearchPanelIsConfiguredToTakeFocusWithoutActivatingApplication() throws {
        let presenter = RecordingPresenter()
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let window = try XCTUnwrap(ActionOverlayWindow(
            controller: controller, screenFrame: ActionModeDesktop.fixtureFrame, presenter: presenter
        ))
        defer { window.dismiss() }
        let baseWindow: NSWindow = window
        let panel = try XCTUnwrap(baseWindow as? NSPanel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertEqual(panel.contentView?.acceptsFirstMouse(for: nil), true)
        window.show()
        XCTAssertEqual(presenter.presented, [ObjectIdentifier(window)])
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.firstResponder is NSTextView)
    }

    func testPanelCentersAboveMiddleOfItsScreen() throws {
        let controller = ActionModeController(settings: MockSettings(), desktop: .fixture)
        let screen = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
        let window = try XCTUnwrap(ActionOverlayWindow(controller: controller, screenFrame: screen))
        defer { window.dismiss() }
        XCTAssertEqual(window.frame, CGRect(x: -1920 + 960 - 290, y: 200 + 540 - 210 + 100, width: 580, height: 420))
    }

    func testLosingKeyFocusCancelsMode() async throws {
        let access = IdleActionAccess()
        let controller = ActionModeController(
            settings: MockSettings(), access: access, workspace: ManualActivationWorkspace(), desktop: .fixture
        )
        let delegate = CancelRecorder()
        controller.delegate = delegate
        controller.activate()
        let window = try XCTUnwrap(controller.overlayWindow)
        window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: window))
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(delegate.cancelCount, 1)
        XCTAssertFalse(window.isVisible)
        await controller.drain()
    }

    func testAppSwitchCancelsModeAndEndsObservation() async {
        let workspace = ManualActivationWorkspace()
        let controller = ActionModeController(
            settings: MockSettings(), access: IdleActionAccess(), workspace: workspace, desktop: .fixture
        )
        let delegate = CancelRecorder()
        controller.delegate = delegate
        controller.activate()
        XCTAssertEqual(workspace.observerCount, 1)
        workspace.activateAnotherApplication()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(delegate.cancelCount, 1)
        XCTAssertEqual(workspace.observerCount, 0)
        await controller.drain()
    }

    /// Regression (flake root cause): any app activation on the machine running the tests used to cancel a mode
    /// mid-test. Controllers now hear app switches only through their injected workspace.
    func testRealWorkspaceActivationDoesNotReachInjectedController() async {
        let controller = ActionModeController(
            settings: MockSettings(), access: IdleActionAccess(), workspace: ManualActivationWorkspace(),
            desktop: .fixture
        )
        controller.activate()
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared
        )
        await Task.yield()
        XCTAssertTrue(controller.isActive)
        controller.shutdown()
        await controller.drain()
    }

    // MARK: - Private

    /// The panel on a fixed screen, ordered in without real keyboard focus.
    private func makeWindow(
        _ controller: ActionModeController,
        fieldEditor: NSTextView? = nil
    )
        -> ActionOverlayWindow? {
        ActionOverlayWindow(
            controller: controller,
            screenFrame: ActionModeDesktop.fixtureFrame,
            presenter: OrderFrontOnlyPresenter(),
            fieldEditor: fieldEditor
        )
    }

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

// MARK: - RecordingPresenter

private final class RecordingPresenter: OverlayPresenting {
    var presented: [ObjectIdentifier] = []

    func presentAsKey(_ window: NSWindow) {
        presented.append(ObjectIdentifier(window))
        window.orderFront(nil)
    }
}

// MARK: - CancelRecorder

private final class CancelRecorder: ActionModeDelegate {
    var cancelCount = 0

    func actionModeDidExecute(action _: ActionItem) {}

    func actionModeDidCancel() {
        cancelCount += 1
    }
}

// MARK: - PrivatePasteboardFieldEditor

/// Field editor whose clipboard commands use a private pasteboard, so the test never touches the user's clipboard.
private final class PrivatePasteboardFieldEditor: NSTextView {
    // MARK: - Lifecycle

    init() {
        super.init(frame: .zero)
        isFieldEditor = true
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    // MARK: - Internal

    let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.phil.mouseless.tests.\(UUID().uuidString)"))

    override func copy(_: Any?) {
        copySelection()
    }

    override func cut(_: Any?) {
        copySelection()
        insertText("", replacementRange: selectedRange())
    }

    override func paste(_: Any?) {
        insertText(pasteboard.string(forType: .string) ?? "", replacementRange: selectedRange())
    }

    /// AppKit enables Paste by looking at the general pasteboard; this editor pastes from its own.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)) {
            return pasteboard.string(forType: .string) != nil
        }
        return super.validateUserInterfaceItem(item)
    }

    // MARK: - Private

    private func copySelection() {
        pasteboard.clearContents()
        pasteboard.setString((string as NSString).substring(with: selectedRange()), forType: .string)
    }
}

// MARK: - IdleActionAccess

/// Accessibility fake whose scan never produces results: the panel stays in its loading state.
private actor IdleActionAccess: AccessibilityAccessing {
    nonisolated func scanUpdates(_: ScanRequest) -> AccessibilityScanStream {
        AccessibilityScanStream { _ in }
    }

    func scan(_: ScanRequest) throws -> ScanSnapshot {
        throw AccessibilityScanError.cancelled
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    func perform(_: TargetOperationRequest) -> TargetOperationResult {
        .staleTarget
    }
}
