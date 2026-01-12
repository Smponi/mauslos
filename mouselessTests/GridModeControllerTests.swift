//
//  GridModeControllerTests.swift
//  mouselessTests
//
//  Tests for GridModeController state machine
//

import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - GridModeControllerTests

final class GridModeControllerTests: XCTestCase {
    var controller: GridModeController!
    var mockDelegate: MockGridDelegate!

    override func setUp() {
        super.setUp()
        controller = GridModeController()
        mockDelegate = MockGridDelegate()
        controller.delegate = mockDelegate
    }

    override func tearDown() {
        controller.deactivate()
        controller = nil
        mockDelegate = nil
        super.tearDown()
    }

    // MARK: - Activation / Deactivation

    func testActivateSetsStateToSelectingColumn() {
        controller.activate()

        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(controller.state, .selectingColumn)
    }

    func testDeactivateClearsState() {
        controller.activate()
        controller.deactivate()

        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.state, .selectingColumn)
    }

    func testMultipleActivateIsIdempotent() {
        controller.activate()
        controller.activate()

        XCTAssertTrue(controller.isActive)
    }

    // MARK: - Column Selection

    func testColumnSelectionAdvancesToSelectingCell() {
        controller.activate()

        // Press 'A' key (first column)
        let keyCode: UInt16 = 0x00
        let consumed = controller.handleKeyCode(keyCode, modifiers: [])

        XCTAssertTrue(consumed)
        XCTAssertEqual(controller.state, .selectingCell(column: 0))
    }

    func testAllColumnsCanBeSelected() {
        let columnKeyCodes: [UInt16] = [
            0x00, 0x01, 0x02, 0x03, 0x05, // A S D F G
            0x04, 0x26, 0x28, 0x25, 0x29, // H J K L ;
        ]

        for (index, keyCode) in columnKeyCodes.enumerated() {
            controller.activate()
            let consumed = controller.handleKeyCode(keyCode, modifiers: [])

            XCTAssertTrue(consumed, "Column key \(index) should be consumed")
            XCTAssertEqual(controller.state, .selectingCell(column: index))
            controller.deactivate()
        }
    }

    func testInvalidKeyDoesNotSelectColumn() {
        controller.activate()

        // Press a non-column key
        let consumed = controller.handleKeyCode(0x35, modifiers: []) // ESC

        XCTAssertFalse(consumed)
        XCTAssertEqual(controller.state, .selectingColumn)
    }

    // MARK: - Cell Selection

    func testCellSelectionAdvancesToCellSelected() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Select column A

        // Press 'Q' key (first cell)
        let consumed = controller.handleKeyCode(0x0C, modifiers: [])

        XCTAssertTrue(consumed)
        if case let .cellSelected(col, row) = controller.state {
            XCTAssertEqual(col, 0)
            XCTAssertEqual(row, 0)
        } else {
            XCTFail("State should be cellSelected")
        }
    }

    func testCellSelectionMoveCursor() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Column A
        _ = controller.handleKeyCode(0x0C, modifiers: []) // Cell Q

        XCTAssertEqual(mockDelegate.moveCursorCallCount, 1)
    }

    // MARK: - Backspace Navigation

    func testBackspaceFromSelectingColumnReturnsFalse() {
        controller.activate()

        let consumed = controller.handleBackspace()

        XCTAssertFalse(consumed)
        XCTAssertEqual(controller.state, .selectingColumn)
    }

    func testBackspaceFromSelectingCellGoesBackToColumn() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Select column

        let consumed = controller.handleBackspace()

        XCTAssertTrue(consumed)
        XCTAssertEqual(controller.state, .selectingColumn)
    }

    func testBackspaceFromCellSelectedGoesBackToSelectingCell() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Column
        _ = controller.handleKeyCode(0x0C, modifiers: []) // Cell

        let consumed = controller.handleBackspace()

        XCTAssertTrue(consumed)
        if case let .selectingCell(col) = controller.state {
            XCTAssertEqual(col, 0)
        } else {
            XCTFail("State should be selectingCell")
        }
    }

    // MARK: - Click Actions

    func testSpaceKeyTriggersClickInCellSelected() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Column
        _ = controller.handleKeyCode(0x0C, modifiers: []) // Cell

        let consumed = controller.handleKeyCode(0x31, modifiers: []) // Space

        XCTAssertTrue(consumed)
        XCTAssertEqual(mockDelegate.didClickCallCount, 1)
        XCTAssertEqual(mockDelegate.lastClickAction, .leftClick)
    }

    func testEnterKeyTriggersClickInCellSelected() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: [])
        _ = controller.handleKeyCode(0x0C, modifiers: [])

        let consumed = controller.handleKeyCode(0x24, modifiers: []) // Enter

        XCTAssertTrue(consumed)
        XCTAssertEqual(mockDelegate.didClickCallCount, 1)
    }

    func testShiftModifierTriggersRightClick() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: [])
        _ = controller.handleKeyCode(0x0C, modifiers: [])

        // Use the configured right-click modifier from UserSettings
        let rightClickModifier = UserSettings.shared.gridRightClickModifier.flag
        let consumed = controller.handleKeyCode(0x31, modifiers: rightClickModifier)

        XCTAssertTrue(consumed)
        XCTAssertEqual(mockDelegate.lastClickAction, .rightClick)
    }

    func testSubCellKeyTriggersPositionClick() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: []) // Column A
        _ = controller.handleKeyCode(0x0C, modifiers: []) // Cell Q (selects cell)

        // Now press another key for sub-position
        let consumed = controller.handleKeyCode(0x01, modifiers: []) // S key

        XCTAssertTrue(consumed)
        XCTAssertEqual(mockDelegate.selectPositionCallCount, 1)
    }

    // MARK: - Movement

    func testAllowsMovementOnlyWhenCellSelected() {
        controller.activate()
        XCTAssertFalse(controller.allowsMovement)

        _ = controller.handleKeyCode(0x00, modifiers: []) // Column
        XCTAssertFalse(controller.allowsMovement)

        _ = controller.handleKeyCode(0x0C, modifiers: []) // Cell
        XCTAssertTrue(controller.allowsMovement)
    }

    func testAllowsMovementFalseWhenInactive() {
        XCTAssertFalse(controller.allowsMovement)
    }

    // MARK: - Edge Cases

    func testHandleKeyCodeWhenInactive() {
        let consumed = controller.handleKeyCode(0x00, modifiers: [])
        XCTAssertFalse(consumed)
    }

    func testHandleBackspaceWhenInactive() {
        let consumed = controller.handleBackspace()
        XCTAssertFalse(consumed)
    }
}

// MARK: - MockGridDelegate

final class MockGridDelegate: GridModeDelegate {
    var moveCursorCallCount = 0
    var lastMoveCursorPoint: CGPoint?

    var selectPositionCallCount = 0
    var lastSelectPosition: CGPoint?
    var lastSelectAction: GridClickAction?

    var didClickCallCount = 0
    var lastClickAction: GridClickAction?

    var cancelCallCount = 0

    // MARK: - Drag Operations

    var startDragCallCount = 0
    var completeDragCallCount = 0
    var lastCompleteDragPoint: CGPoint?
    var cancelDragCallCount = 0

    func gridModeDidMoveCursor(to point: CGPoint) {
        moveCursorCallCount += 1
        lastMoveCursorPoint = point
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        selectPositionCallCount += 1
        lastSelectPosition = point
        lastSelectAction = action
    }

    func gridModeDidClick(action: GridClickAction) {
        didClickCallCount += 1
        lastClickAction = action
    }

    func gridModeDidCancel() {
        cancelCallCount += 1
    }

    func gridModeDidStartDrag() {
        startDragCallCount += 1
    }

    func gridModeDidCompleteDrag(at point: CGPoint) {
        completeDragCallCount += 1
        lastCompleteDragPoint = point
    }

    func gridModeDidCancelDrag() {
        cancelDragCallCount += 1
    }
}
