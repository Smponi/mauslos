//
//  ClickConfigTests.swift
//  mouselessTests
//
//  Tests for click configuration and scroll acceleration
//

@testable import mouseless
import XCTest

// MARK: - ClickConfigTests

final class ClickConfigTests: XCTestCase {
    // MARK: - Data Model Tests

    func testClickActionConfigCreation() {
        let config = ClickActionConfig(
            mouseButton: .middle,
            clickType: .double,
            intentionalModifiers: CGEventFlags.maskCommand.rawValue
        )

        XCTAssertEqual(config.mouseButton, .middle)
        XCTAssertEqual(config.clickType, .double)
        XCTAssertTrue(config.modifierFlags.contains(.maskCommand))
    }

    func testClickActionConfigDisplayName() {
        // Test with modifiers
        let cmdClick = ClickActionConfig(
            mouseButton: .left,
            clickType: .single,
            intentionalModifiers: CGEventFlags.maskCommand.rawValue
        )
        XCTAssertTrue(cmdClick.displayName.contains("⌘"))
        XCTAssertTrue(cmdClick.displayName.contains("Left Click"))

        // Test double click
        let doubleRight = ClickActionConfig(
            mouseButton: .right,
            clickType: .double,
            intentionalModifiers: 0
        )
        XCTAssertTrue(doubleRight.displayName.contains("Double"))
        XCTAssertTrue(doubleRight.displayName.contains("Right Click"))
    }

    func testModeClickConfigDefaults() {
        let config = ModeClickConfig.default

        // Normal mode should have some defaults
        XCTAssertFalse(config.normalMode.isEmpty)
        XCTAssertNotNil(config.normalMode[0x31]) // Space
        XCTAssertNotNil(config.normalMode[0x0C]) // Q

        // Grid mode should have defaults
        XCTAssertFalse(config.gridMode.isEmpty)
        XCTAssertNotNil(config.gridMode[0x31]) // Space

        // Hint mode should have defaults
        XCTAssertFalse(config.hintMode.isEmpty)
    }

    func testMouseButtonProperties() {
        XCTAssertEqual(MouseButton.left.cgButton, .left)
        XCTAssertEqual(MouseButton.right.cgButton, .right)
        XCTAssertEqual(MouseButton.middle.cgButton, .center)

        let (leftDown, leftUp) = MouseButton.left.eventTypes
        XCTAssertEqual(leftDown, .leftMouseDown)
        XCTAssertEqual(leftUp, .leftMouseUp)

        let (middleDown, middleUp) = MouseButton.middle.eventTypes
        XCTAssertEqual(middleDown, .otherMouseDown)
        XCTAssertEqual(middleUp, .otherMouseUp)
    }

    func testClickTypeProperties() {
        XCTAssertEqual(ClickType.single.label, "Single")
        XCTAssertEqual(ClickType.double.label, "Double")
        XCTAssertEqual(ClickType.triple.label, "Triple")
    }

    // MARK: - Settings Persistence Tests

    func testModeClickConfigCodable() throws {
        var original = ModeClickConfig()
        original.normalMode[0x0C] = ClickActionConfig(
            mouseButton: .middle,
            clickType: .double,
            intentionalModifiers: CGEventFlags.maskShift.rawValue
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ModeClickConfig.self, from: encoded)

        XCTAssertEqual(decoded.normalMode[0x0C]?.mouseButton, .middle)
        XCTAssertEqual(decoded.normalMode[0x0C]?.clickType, .double)
        XCTAssertTrue(decoded.normalMode[0x0C]?.modifierFlags.contains(.maskShift) ?? false)
    }

    // MARK: - Modifier Tests

    func testModifierFlagsComposition() {
        let flags: UInt64 = CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue

        let config = ClickActionConfig(
            mouseButton: .left,
            clickType: .single,
            intentionalModifiers: flags
        )

        XCTAssertTrue(config.modifierFlags.contains(.maskCommand))
        XCTAssertTrue(config.modifierFlags.contains(.maskShift))
        XCTAssertFalse(config.modifierFlags.contains(.maskAlternate))
    }

    func testEmptyModifiers() {
        let config = ClickActionConfig(
            mouseButton: .left,
            clickType: .single,
            intentionalModifiers: 0
        )

        XCTAssertFalse(config.modifierFlags.contains(.maskCommand))
        XCTAssertFalse(config.modifierFlags.contains(.maskShift))
        XCTAssertFalse(config.modifierFlags.contains(.maskAlternate))
        XCTAssertFalse(config.modifierFlags.contains(.maskControl))
    }
}

// MARK: - ClickIntegrationTests

final class ClickIntegrationTests: XCTestCase {
    var mockMouse: MockMouseController!
    var mockSettings: MockSettings!

    override func setUp() {
        super.setUp()
        mockMouse = MockMouseController()
        mockSettings = MockSettings()
    }

    override func tearDown() {
        mockMouse = nil
        mockSettings = nil
        super.tearDown()
    }

    func testClickWithEmptyModifiers() {
        mockMouse.click(modifiers: [])

        XCTAssertEqual(mockMouse.clickCallCount, 1)
        XCTAssertEqual(mockMouse.clickCalledWithModifiers.first, [])
    }

    func testClickWithCommandModifier() {
        mockMouse.click(modifiers: .maskCommand)

        XCTAssertEqual(mockMouse.clickCallCount, 1)
        XCTAssertTrue(mockMouse.clickCalledWithModifiers.first?.contains(.maskCommand) ?? false)
    }

    func testPerformClickCalled() {
        mockMouse.performClick(button: .middle, clickType: .double, modifiers: .maskShift)

        XCTAssertEqual(mockMouse.performClickCallCount, 1)
        XCTAssertEqual(mockMouse.performClickCalledWith.first?.button, .middle)
        XCTAssertEqual(mockMouse.performClickCalledWith.first?.clickType, .double)
        XCTAssertTrue(mockMouse.performClickCalledWith.first?.modifiers.contains(.maskShift) ?? false)
    }

    func testStopScrollingCalled() {
        mockMouse.stopScrolling()

        XCTAssertEqual(mockMouse.stopScrollingCallCount, 1)
    }

    func testMockSettingsClickConfig() {
        // Default config should have entries
        XCTAssertFalse(mockSettings.modeClickConfig.normalMode.isEmpty)

        // Modify config
        mockSettings.modeClickConfig.normalMode[0xFF] = ClickActionConfig(
            mouseButton: .button4,
            clickType: .triple,
            intentionalModifiers: 0
        )

        XCTAssertNotNil(mockSettings.modeClickConfig.normalMode[0xFF])
        XCTAssertEqual(mockSettings.modeClickConfig.normalMode[0xFF]?.mouseButton, .button4)
    }

    func testScrollSettingsDefaults() {
        XCTAssertEqual(mockSettings.scrollSpeed, 5.0)
        XCTAssertTrue(mockSettings.scrollAcceleration)
        XCTAssertEqual(mockSettings.scrollAccelerationMax, 3.0)
    }
}
