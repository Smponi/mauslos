//
//  ClickIntegrationTests.swift
//  mouselessTests
//
//  Tests click-facing protocol integration with mock controllers.
//

@testable import mouseless
import XCTest

// MARK: - ClickIntegrationTests

final class ClickIntegrationTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        mockMouse = MockMouseController()
        mockSettings = MockSettings()
    }

    func testMockSettingsClickConfig() {
        XCTAssertFalse(mockSettings.modeClickConfig.normalMode.isEmpty)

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

    // MARK: - Private

    private var mockMouse = MockMouseController()
    private var mockSettings = MockSettings()
}
