import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - TestFlags

enum TestFlags {
    static let leftOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
    static let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
    static let bothOptions = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x60)
    static let leftCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
    static let rightCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x10)
    static let leftControl = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x01)
    static let rightControl = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x20_00)
    static let leftShift = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02)
    static let rightShift = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x04)
    /// Arrow keys carry these; Caps Lock may be on at any time; real events set the non-coalesced bit.
    static let functionKey = CGEventFlags(rawValue: 0x80_00_00)
    static let numericPad = CGEventFlags(rawValue: 0x20_00_00)
    static let capsLock = CGEventFlags(rawValue: 0x1_00_00)
    static let nonCoalesced = CGEventFlags(rawValue: 0x100)
}

// MARK: - ActivationModifierSetTests

@MainActor
final class ActivationModifierSetTests: XCTestCase {
    // MARK: - Internal

    func testEntryAndInLayerMatrixForRightOption() {
        let rightOption = ActivationModifierSet.default
        let cases: [MatrixCase] = [
            // Right ⌥ (default)
            MatrixCase(TestFlags.rightOption, rightOption, .exact, entry: true, stay: true),
            MatrixCase(TestFlags.leftOption, rightOption, .exact, entry: false, stay: false),
            MatrixCase(TestFlags.bothOptions, rightOption, .exact, entry: false, stay: false),
            MatrixCase(.maskAlternate, rightOption, .exact, entry: false, stay: false), // synthesized: no device bits
            MatrixCase(
                [
                    TestFlags.rightOption,
                    TestFlags.functionKey,
                    TestFlags.numericPad,
                    TestFlags.capsLock,
                    TestFlags.nonCoalesced,
                ],
                rightOption, .exact, entry: true, stay: true
            ),
            MatrixCase([TestFlags.rightOption, TestFlags.leftCommand], rightOption, .exact, entry: false, stay: false),
            MatrixCase([TestFlags.rightOption, TestFlags.leftControl], rightOption, .exact, entry: false, stay: false),
            MatrixCase([TestFlags.rightOption, TestFlags.leftShift], rightOption, .exact, entry: false, stay: true),
            MatrixCase([TestFlags.rightOption, TestFlags.leftCommand], rightOption, .superset, entry: true, stay: true),
            MatrixCase(
                [TestFlags.leftOption, TestFlags.leftCommand],
                rightOption,
                .superset,
                entry: false,
                stay: false
            ),
            MatrixCase([], rightOption, .exact, entry: false, stay: false),
        ]
        assertMatrix(cases)
    }

    func testEntryAndInLayerMatrixForEitherSideAndCombinations() {
        let eitherOption = ActivationModifierSet.legacyDefault
        let controlOption = ActivationModifierSet(keys: [.control, .option])
        let cases: [MatrixCase] = [
            MatrixCase(TestFlags.leftOption, eitherOption, .exact, entry: true, stay: true),
            MatrixCase(.maskAlternate, eitherOption, .exact, entry: true, stay: true),
            MatrixCase([TestFlags.leftOption, TestFlags.rightCommand], eitherOption, .exact, entry: false, stay: false),
            MatrixCase(
                [TestFlags.leftOption, TestFlags.rightCommand],
                eitherOption,
                .superset,
                entry: true,
                stay: true
            ),
            MatrixCase([TestFlags.leftOption, TestFlags.leftShift], eitherOption, .exact, entry: false, stay: true),
            // ⌃⌥
            MatrixCase([TestFlags.leftControl, TestFlags.leftOption], controlOption, .exact, entry: true, stay: true),
            MatrixCase([TestFlags.rightControl, TestFlags.rightOption], controlOption, .exact, entry: true, stay: true),
            MatrixCase(TestFlags.leftOption, controlOption, .exact, entry: false, stay: false),
            MatrixCase(
                [TestFlags.leftControl, TestFlags.leftOption, TestFlags.leftCommand],
                controlOption, .exact, entry: false, stay: false
            ),
            MatrixCase(
                [TestFlags.leftControl, TestFlags.leftOption, TestFlags.functionKey, TestFlags.numericPad],
                controlOption, .exact, entry: true, stay: true
            ),
        ]
        assertMatrix(cases)
    }

    func testLeftSideMirrorsRightSide() {
        let leftCommand = ActivationModifierSet(keys: [.command], side: .left)
        XCTAssertTrue(leftCommand.allowsEntry(TestFlags.leftCommand, policy: .exact))
        XCTAssertFalse(leftCommand.allowsEntry(TestFlags.rightCommand, policy: .exact))
        let rightControl = ActivationModifierSet(keys: [.control], side: .right)
        XCTAssertTrue(rightControl.allowsEntry(TestFlags.rightControl, policy: .exact))
        XCTAssertFalse(rightControl.allowsEntry(TestFlags.leftControl, policy: .exact))
    }

    func testHeldSubsetHonorsSide() {
        let controlOption = ActivationModifierSet(keys: [.control, .option])
        XCTAssertTrue(controlOption.heldModifiersAreSubset(TestFlags.leftControl))
        XCTAssertFalse(controlOption.heldModifiersAreSubset(TestFlags.leftCommand))
        XCTAssertFalse(controlOption.heldModifiersAreSubset([]))
        XCTAssertFalse(ActivationModifierSet.default.heldModifiersAreSubset(TestFlags.leftOption))
    }

    func testRecorderKeepsSideOnlyForSingleKey() {
        XCTAssertEqual(ActivationModifierSet.recorded(fromRawFlags: TestFlags.rightOption.rawValue), .default)
        XCTAssertEqual(
            ActivationModifierSet.recorded(fromRawFlags: TestFlags.leftCommand.rawValue),
            ActivationModifierSet(keys: [.command], side: .left)
        )
        XCTAssertEqual(
            ActivationModifierSet.recorded(fromRawFlags: TestFlags.bothOptions.rawValue),
            .legacyDefault
        )
        XCTAssertEqual(
            ActivationModifierSet.recorded(fromRawFlags: TestFlags.rightControl.rawValue | TestFlags.rightOption
                .rawValue),
            ActivationModifierSet(keys: [.control, .option])
        )
    }

    func testCodableDecodesPreSideDataAsEitherSide() throws {
        let legacy = Data(#"{"rawValue":524288}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ActivationModifierSet.self, from: legacy), .legacyDefault)
        let encoded = try JSONEncoder().encode(ActivationModifierSet.default)
        XCTAssertEqual(try JSONDecoder().decode(ActivationModifierSet.self, from: encoded), .default)
    }

    func testDefaultIsRightOption() {
        XCTAssertEqual(ActivationModifierSet.default.keys, [.option])
        XCTAssertEqual(ActivationModifierSet.default.side, .right)
    }

    func testSanitizedFallsBackToDefaultWhenEmpty() {
        XCTAssertEqual(ActivationModifierSet(rawValue: 0).sanitized, .default)
        XCTAssertEqual(ActivationModifierSet(keys: [.command], side: .left).sanitized.side, .left)
    }

    func testLabels() {
        let selection = ActivationModifierSet(keys: [.control, .shift])

        XCTAssertEqual(selection.symbolLabel, "⌃ ⇧")
        XCTAssertEqual(selection.descriptiveLabel, "Control + Shift")
        // Side words are localized; the test host follows the system language.
        XCTAssertEqual(ActivationModifierSet.default.descriptiveLabel, String(localized: "Right \("Option")"))
        XCTAssertEqual(ActivationModifierSet.default.displaySymbols, String(localized: "Right \("⌥")"))
        XCTAssertEqual(ActivationModifierSet(keys: [.option, .control]).displaySymbols, "⌃ ⌥")
    }

    // MARK: - Private

    private func assertMatrix(_ cases: [MatrixCase], file: StaticString = #filePath, line: UInt = #line) {
        for testCase in cases {
            XCTAssertEqual(
                testCase.set.allowsEntry(testCase.flags, policy: testCase.policy),
                testCase.entry,
                "entry \(testCase)",
                file: file,
                line: line
            )
            XCTAssertEqual(
                testCase.set.allowsStaying(testCase.flags, policy: testCase.policy),
                testCase.stay,
                "stay \(testCase)",
                file: file,
                line: line
            )
        }
    }
}

// MARK: - MatrixCase

private struct MatrixCase: CustomStringConvertible {
    // MARK: - Lifecycle

    init(
        _ flags: CGEventFlags,
        _ set: ActivationModifierSet,
        _ policy: ActivationMatchPolicy,
        entry: Bool,
        stay: Bool
    ) {
        self.flags = flags
        self.set = set
        self.policy = policy
        self.entry = entry
        self.stay = stay
    }

    // MARK: - Internal

    let flags: CGEventFlags
    let set: ActivationModifierSet
    let policy: ActivationMatchPolicy
    let entry: Bool
    let stay: Bool

    var description: String {
        "flags 0x\(String(flags.rawValue, radix: 16)) set \(set.descriptiveLabel) \(policy)"
    }
}
