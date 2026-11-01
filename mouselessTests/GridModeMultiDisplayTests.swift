@testable import mouseless
import XCTest

// MARK: - GridModeMultiDisplayTests

@MainActor
final class GridModeMultiDisplayTests: XCTestCase {
    /// Grid targets the display under the cursor and reports global points on it (Paket 03).
    func testCellSelectionOnExternalDisplayReportsGlobalPoint() throws {
        let external = try XCTUnwrap(DisplayArrangement.all[1].externalDisplay)
        let controller = GridModeController(settings: MockSettings()) { external }
        let delegate = MockGridDelegate()
        controller.delegate = delegate
        defer { controller.deactivate() }

        controller.activate()
        XCTAssertTrue(controller.handleKeyCode(0x00, modifiers: [])) // A: column 0
        XCTAssertTrue(controller.handleKeyCode(0x0C, modifiers: [])) // Q: row 0

        XCTAssertEqual(delegate.lastMoveCursorPoint, GlobalPoint(x: 1640, y: -434))
    }

    func testActivationWithoutDisplayCancels() {
        let controller = GridModeController(settings: MockSettings()) { nil }
        let delegate = MockGridDelegate()
        controller.delegate = delegate

        controller.activate()

        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(delegate.cancelCallCount, 1)
    }
}
