import AppKit
@testable import mouseless
import XCTest

@MainActor
final class ActionOverlayWindowTests: XCTestCase {
    func testSearchOverlayDoesNotTakeFocusFromTargetApplication() throws {
        let controller = ActionModeController(settings: MockSettings())
        let window = ActionOverlayWindow(controller: controller)
        defer { window.dismiss() }
        let baseWindow: NSWindow = window
        let panel = try XCTUnwrap(baseWindow as? NSPanel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertEqual(panel.contentView?.acceptsFirstMouse(for: nil), true)
        window.show()
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }
}
