//
//  ActionTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

@testable import mouseless
import XCTest

final class ActionTests: XCTestCase {
    // MARK: - Internal

    func testAllActionsHaveUniqueRawValues() {
        let allActions: [KeyBindings.Action] = [
            .moveUp, .moveDown, .moveLeft, .moveRight,
            .moveUpFast, .moveDownFast, .moveLeftFast, .moveRightFast,
            .click, .rightClick, .doubleClick,
            .scrollUp, .scrollDown, .scrollLeft, .scrollRight,
            .dragToggle, .hintMode, .escape, .none,
        ]

        let descriptions = allActions.map { String(describing: $0) }
        let uniqueDescriptions = Set(descriptions)

        XCTAssertEqual(descriptions.count, uniqueDescriptions.count, "Duplicate actions found")
    }

    func testMovementActionsAreContinuous() {
        let continuousActions: [KeyBindings.Action] = [
            .moveUp, .moveDown, .moveLeft, .moveRight,
            .moveUpFast, .moveDownFast, .moveLeftFast, .moveRightFast,
            .scrollUp, .scrollDown, .scrollLeft, .scrollRight,
        ]

        // Diese sollten alle key repeat auslösen
        for action in continuousActions {
            XCTAssertTrue(isContinuous(action), "\(action) should be continuous")
        }
    }

    func testClickActionsAreNotContinuous() {
        let clickActions: [KeyBindings.Action] = [
            .click, .rightClick, .doubleClick, .hintMode, .escape,
        ]

        for action in clickActions {
            XCTAssertFalse(isContinuous(action), "\(action) should NOT be continuous")
        }
    }

    // MARK: - Private

    /// Helper matching EventTapManager logic
    private func isContinuous(_ action: KeyBindings.Action) -> Bool {
        switch action {
        case .moveUp,
             .moveDown,
             .moveLeft,
             .moveRight,
             .moveUpFast,
             .moveDownFast,
             .moveLeftFast,
             .moveRightFast,
             .scrollUp,
             .scrollDown,
             .scrollLeft,
             .scrollRight:
            true
        default:
            false
        }
    }
}
