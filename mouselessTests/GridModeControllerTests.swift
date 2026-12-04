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
    var controller = GridModeController(settings: MockSettings())
    var mockDelegate = MockGridDelegate()

    override func setUp() {
        super.setUp()
        controller = GridModeController(settings: MockSettings())
        mockDelegate = MockGridDelegate()
        controller.delegate = mockDelegate
    }

    override func tearDown() {
        controller.deactivate()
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

    // MARK: - Commit

    func testSpaceCommitsAtThePointer() throws {
        selectCell()

        XCTAssertTrue(controller.handleKeyCode(0x31, modifiers: [])) // Space

        let commit = try XCTUnwrap(mockDelegate.commits.last)
        XCTAssertEqual(commit.target, .pointer, "Space clicks where the pointer is, after nudging too")
        XCTAssertEqual(commit.intent, .plain)
        XCTAssertFalse(controller.isActive)
    }

    func testReturnCommitsAtThePointer() {
        selectCell()

        XCTAssertTrue(controller.handleKeyCode(0x24, modifiers: [])) // Return

        XCTAssertEqual(mockDelegate.commits.map(\.target), [.pointer])
    }

    func testControlCommitsARightClick() {
        selectCell()

        XCTAssertTrue(controller.handleKeyCode(0x31, modifiers: .maskControl))

        XCTAssertEqual(mockDelegate.commits.last?.intent, GridClickIntent(isRightClick: true))
    }

    func testCommandIsPassedToTheClickAndShiftIsNot() {
        selectCell()

        XCTAssertTrue(controller.handleKeyCode(0x31, modifiers: [.maskCommand, .maskShift]))

        XCTAssertEqual(mockDelegate.commits.last?.intent, GridClickIntent(passedModifiers: .maskCommand))
    }

    func testSubCellKeyCommitsItsPosition() throws {
        selectCell()

        XCTAssertTrue(controller.handleKeyCode(0x01, modifiers: [])) // S: home row, 2nd key

        let commit = try XCTUnwrap(mockDelegate.commits.last)
        guard case let .position(point) = commit.target else {
            return XCTFail("a position key commits its sub-position")
        }
        XCTAssertTrue(commit.cell.contains(point))
        XCTAssertNotEqual(point, commit.cellCenter)
    }

    // MARK: - Intent strip

    @MainActor
    func testIntentStripWaitsForHesitation() async {
        controller = GridModeController(settings: MockSettings(), intentDelay: .zero)
        controller.delegate = mockDelegate
        selectCell()
        XCTAssertFalse(controller.isIntentVisible, "fluent typing never sees the strip")

        await controller.pendingIntentReveal?.value

        XCTAssertTrue(controller.isIntentVisible)
    }

    func testMeaningfulModifierShowsIntentAtOnce() {
        controller = GridModeController(settings: MockSettings(), intentDelay: .seconds(60))
        controller.delegate = mockDelegate
        selectCell()

        controller.handleFlagsChanged(.maskControl)

        XCTAssertTrue(controller.isIntentVisible)
        XCTAssertEqual(controller.intent, GridClickIntent(isRightClick: true))
    }

    func testNoIntentStripWhilePickingADrag() {
        controller = GridModeController(settings: MockSettings(), intentDelay: .seconds(60))
        controller.offersClickIntent = false
        selectCell()

        controller.handleFlagsChanged(.maskControl)

        XCTAssertFalse(controller.isIntentVisible)
    }

    func testBackspaceHidesTheIntentStrip() {
        controller = GridModeController(settings: MockSettings(), intentDelay: .seconds(60))
        selectCell()
        controller.handleFlagsChanged(.maskControl)

        XCTAssertTrue(controller.handleBackspace())

        XCTAssertFalse(controller.isIntentVisible)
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

// MARK: - Helpers

extension GridModeControllerTests {
    /// Column A, row Q.
    private func selectCell() {
        controller.activate()
        _ = controller.handleKeyCode(0x00, modifiers: [])
        _ = controller.handleKeyCode(0x0C, modifiers: [])
    }
}

// MARK: - MockGridDelegate

final class MockGridDelegate: GridModeDelegate {
    var moveCursorCallCount = 0
    var lastMoveCursorPoint: GlobalPoint?
    var commits: [GridCommit] = []
    var cancelCallCount = 0

    func gridModeDidMoveCursor(to point: GlobalPoint) {
        moveCursorCallCount += 1
        lastMoveCursorPoint = point
    }

    func gridModeDidCommit(_ commit: GridCommit) {
        commits.append(commit)
    }

    func gridModeDidCancel() {
        cancelCallCount += 1
    }
}

// MARK: - GridCommit + Test

extension GridCommit {
    /// A position-key commit at `point` (drag picks and click tests that do not care about the cell).
    static func at(_ point: GlobalPoint, intent: GridClickIntent = .plain) -> GridCommit {
        GridCommit(
            target: .position(point),
            cellCenter: point,
            cell: GlobalRect(x: point.x - 10, y: point.y - 5, width: 20, height: 10),
            intent: intent
        )
    }
}
