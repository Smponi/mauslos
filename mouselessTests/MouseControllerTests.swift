//
//  MouseControllerTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import XCTest
@testable import mouseless

final class MouseControllerTests: XCTestCase {
    
    func testCurrentPositionIsValid() {
        let position = MouseController.shared.currentPosition
        
        // Position sollte innerhalb des Bildschirms sein
        XCTAssertGreaterThanOrEqual(position.x, 0)
        XCTAssertGreaterThanOrEqual(position.y, 0)
    }
    
    func testMoveChangesPosition() {
        let controller = MouseController.shared
        let initialPosition = controller.currentPosition

        // Move right (vector-based API)
        controller.move(vector: CGVector(dx: 1, dy: 0))

        let newPosition = controller.currentPosition
        XCTAssertGreaterThan(newPosition.x, initialPosition.x)
    }

    func testFastMoveIsFasterThanNormal() {
        let controller = MouseController.shared

        // Reset to known position
        controller.moveTo(CGPoint(x: 500, y: 500))
        let start = controller.currentPosition

        // Normal move (speedMultiplier = 1.0)
        controller.move(vector: CGVector(dx: 1, dy: 0), speedMultiplier: 1.0)
        let afterNormal = controller.currentPosition
        let normalDelta = afterNormal.x - start.x

        // Reset
        controller.moveTo(CGPoint(x: 500, y: 500))

        // Fast move (speedMultiplier = 3.0)
        controller.move(vector: CGVector(dx: 1, dy: 0), speedMultiplier: 3.0)
        let afterFast = controller.currentPosition
        let fastDelta = afterFast.x - 500

        XCTAssertGreaterThan(fastDelta, normalDelta)
    }
}