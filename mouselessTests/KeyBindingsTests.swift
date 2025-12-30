//
//  KeyBindingsTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import XCTest
@testable import mouseless

final class KeyBindingsTests: XCTestCase {
    
    // MARK: - Movement Keys
    
    func testYMapsToMoveLeft() {
        let action = KeyBindings.action(for: 0x10, withShift: false)
        XCTAssertEqual(action, .moveLeft)
    }
    
    func testUMapsToMoveDown() {
        let action = KeyBindings.action(for: 0x20, withShift: false)
        XCTAssertEqual(action, .moveDown)
    }
    
    func testIMapsToMoveUp() {
        let action = KeyBindings.action(for: 0x22, withShift: false)
        XCTAssertEqual(action, .moveUp)
    }
    
    func testOMapsToMoveRight() {
        let action = KeyBindings.action(for: 0x1F, withShift: false)
        XCTAssertEqual(action, .moveRight)
    }
    
    // MARK: - Shift Modifier
    
    func testShiftYMapsToMoveLeftFast() {
        let action = KeyBindings.action(for: 0x10, withShift: true)
        XCTAssertEqual(action, .moveLeftFast)
    }
    
    func testShiftUMapsToMoveDownFast() {
        let action = KeyBindings.action(for: 0x20, withShift: true)
        XCTAssertEqual(action, .moveDownFast)
    }
    
    // MARK: - Click Actions
    
    func testSpaceMapsToClick() {
        let action = KeyBindings.action(for: 0x31, withShift: false)
        XCTAssertEqual(action, .click)
    }
    
    func testEMapsToRightClick() {
        let action = KeyBindings.action(for: 0x0E, withShift: false)
        XCTAssertEqual(action, .rightClick)
    }
    
    // MARK: - Hint Mode
    
    func testFMapsToHintMode() {
        let action = KeyBindings.action(for: 0x03, withShift: false)
        XCTAssertEqual(action, .hintMode)
    }
    
    func testEscapeMapsToEscape() {
        let action = KeyBindings.action(for: 0x35, withShift: false)
        XCTAssertEqual(action, .escape)
    }
    
    // MARK: - Unknown Keys
    
    func testUnknownKeyReturnsNone() {
        let action = KeyBindings.action(for: 0xFF, withShift: false)
        XCTAssertEqual(action, .none)
    }
    
    // MARK: - Character Mapping
    
    func testCharacterMapping() {
        XCTAssertEqual(KeyBindings.character(for: 0x00), "a")
        XCTAssertEqual(KeyBindings.character(for: 0x01), "s")
        XCTAssertEqual(KeyBindings.character(for: 0x02), "d")
        XCTAssertEqual(KeyBindings.character(for: 0x03), "f")
    }
    
    func testUnknownKeyCodeReturnsNil() {
        XCTAssertNil(KeyBindings.character(for: 0xFF))
    }
}