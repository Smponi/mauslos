import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - ActivationModifierSetTests

@MainActor
final class ActivationModifierSetTests: XCTestCase {
    func testMatchesAllSelectedModifiers() {
        let selection = ActivationModifierSet(keys: [.command, .option, .shift])

        XCTAssertTrue(
            selection.matches([.maskCommand, .maskAlternate, .maskShift])
        )
        XCTAssertTrue(
            selection.matches([
                .maskCommand, .maskAlternate, .maskShift, .maskControl,
            ])
        )
        XCTAssertFalse(selection.matches([.maskCommand, .maskAlternate]))
    }

    func testSanitizedFallsBackToDefaultWhenEmpty() {
        XCTAssertEqual(ActivationModifierSet(rawValue: 0).sanitized, .default)
    }

    func testSymbolLabelUsesSelectedKeys() {
        let selection = ActivationModifierSet(keys: [.control, .shift])

        XCTAssertEqual(selection.symbolLabel, "⌃ ⇧")
        XCTAssertEqual(selection.descriptiveLabel, "Control + Shift")
    }
}
