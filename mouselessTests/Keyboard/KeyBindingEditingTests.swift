@testable import mouseless
import XCTest

// MARK: - KeyBindingEditingTests

/// Multi-key bindings, conflicts, resets, layout-aware labels and binding warnings.
@MainActor
final class KeyBindingEditingTests: XCTestCase {
    // MARK: KeyMapEditor

    func testAddingSecondKeyKeepsTheFirst() {
        let mapping = KeyMapEditor.assigning(0x0C, to: .click, in: [0x31: .click])
        XCTAssertEqual(KeyMapEditor.keys(for: .click, in: mapping), [0x0C, 0x31])
    }

    func testConflictIsReportedBeforeAssigning() {
        let mapping: [UInt16: MouseAction] = [0x0E: .rightClick, 0x31: .click]
        XCTAssertEqual(KeyMapEditor.conflict(assigning: 0x0E, to: .click, in: mapping), .rightClick)
        XCTAssertNil(KeyMapEditor.conflict(assigning: 0x31, to: .click, in: mapping), "own key is no conflict")
        XCTAssertNil(KeyMapEditor.conflict(assigning: 0x07, to: .click, in: mapping))
    }

    func testReplacingMovesOnlyThatKey() {
        let mapping: [UInt16: MouseAction] = [0x0E: .rightClick, 0x0F: .rightClick, 0x31: .click, 0x0C: .click]
        let result = KeyMapEditor.assigning(0x0E, to: .click, in: mapping)
        XCTAssertEqual(KeyMapEditor.keys(for: .click, in: result), [0x0C, 0x0E, 0x31])
        XCTAssertEqual(KeyMapEditor.keys(for: .rightClick, in: result), [0x0F], "other keys of both actions stay")
    }

    func testCancelledConflictChangesNothing() {
        // The UI only calls `assigning` after "Replace"; checking the conflict is side-effect free.
        let mapping = UserSettings.defaultKeyMapping
        _ = KeyMapEditor.conflict(assigning: 0x0E, to: .click, in: mapping)
        XCTAssertEqual(mapping, UserSettings.defaultKeyMapping)
    }

    func testRemovingLastKeyUnbindsAction() {
        let result = KeyMapEditor.removing(0x0E, from: [0x0E: .rightClick])
        XCTAssertTrue(KeyMapEditor.keys(for: .rightClick, in: result).isEmpty)
    }

    func testPerActionResetRestoresDefaultsAndReportsTakenKeys() {
        let defaults = UserSettings.defaultKeyMapping
        var mapping = KeyMapEditor.removing(0x0C, from: defaults) // click: only Space left
        mapping = KeyMapEditor.assigning(0x0C, to: .rightClick, in: mapping) // Q now right-clicks
        mapping = KeyMapEditor.assigning(0x07, to: .click, in: mapping) // X added to click

        XCTAssertFalse(KeyMapEditor.isDefault(.click, in: mapping, defaults: defaults))
        XCTAssertEqual(KeyMapEditor.resetConflicts(for: .click, in: mapping, defaults: defaults), [0x0C: .rightClick])

        let reset = KeyMapEditor.resetting(.click, in: mapping, defaults: defaults)
        XCTAssertEqual(KeyMapEditor.keys(for: .click, in: reset), [0x0C, 0x31])
        XCTAssertTrue(KeyMapEditor.isDefault(.click, in: reset, defaults: defaults))
        XCTAssertNil(reset[0x07], "custom key of the reset action is removed")
    }

    // MARK: Layout labels

    func testLabelsFollowInjectedLayout() throws {
        let german = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.German"))
        let usLayout = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.US"))
        XCTAssertEqual(KeyCodeHelper.character(for: 0x10, in: german), "Z", "QWERTZ: physical Y position is Z")
        XCTAssertEqual(KeyCodeHelper.character(for: 0x10, in: usLayout), "Y")
        XCTAssertEqual(KeyCodeHelper.character(for: 0x06, in: german), "Y")
        XCTAssertEqual(KeyCodeHelper.character(for: 0x29, in: german), "Ö")
        XCTAssertEqual(KeyCodeHelper.character(for: 0x31, in: german), "␣")
        XCTAssertEqual(KeyCodeHelper.character(for: 0x7B, in: nil), "←")
    }

    func testLayoutTranslationWithModifiers() throws {
        let german = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.German"))
        let usLayout = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.US"))
        XCTAssertEqual(german.translate(0x0E, modifiers: [.option]), .character("€"))
        XCTAssertEqual(german.translate(0x25, modifiers: [.option]), .character("@"))
        XCTAssertEqual(german.translate(0x17, modifiers: [.option]), .character("["))
        XCTAssertEqual(german.translate(0x31, modifiers: [.option]), .character("\u{A0}"))
        XCTAssertEqual(usLayout.translate(0x0E, modifiers: [.option]), .deadKey)
        XCTAssertEqual(usLayout.translate(0x20, modifiers: [.option]), .deadKey)
        XCTAssertEqual(usLayout.translate(0x22, modifiers: [.option]), .deadKey)
    }

    // MARK: Binding warnings

    func testOneSidedActivationNeverWarns() throws {
        let german = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.German"))
        XCTAssertNil(KeyBindingAdvisor.warning(for: 0x0E, activation: .default, layout: german))
    }

    func testEitherSideOptionWarnsAboutCharactersAndDeadKeys() throws {
        let german = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.German"))
        let usLayout = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.US"))
        let warning = KeyBindingAdvisor.warning(for: 0x0E, activation: .legacyDefault, layout: german)
        XCTAssertEqual(warning?.kind, .typesCharacter("€"))
        XCTAssertEqual(warning?.combo, "⌥ E")
        XCTAssertEqual(
            KeyBindingAdvisor.warning(for: 0x20, activation: .legacyDefault, layout: usLayout)?.kind,
            .deadKey
        )
    }

    func testKnownShortcutsWarn() {
        let commandOption = ActivationModifierSet(keys: [.command, .option])
        XCTAssertEqual(
            KeyBindingAdvisor.warning(for: 0x22, activation: commandOption, layout: nil)?.kind,
            .shortcut(.developerToolsAndFinder)
        )
        let controlOption = ActivationModifierSet(keys: [.control, .option])
        XCTAssertEqual(
            KeyBindingAdvisor.warning(for: 0x03, activation: controlOption, layout: nil)?.kind,
            .shortcut(.windowManagers)
        )
        XCTAssertNil(
            KeyBindingAdvisor.warning(for: 0x10, activation: controlOption, layout: nil),
            "⌃⌥Y is free in Rectangle and Magnet"
        )
    }

    func testControlCombinationsAreNotTreatedAsTyping() throws {
        // UCKeyTranslate reports € for ⌃⌥E on German, but ⌃ combinations never insert text.
        let german = try XCTUnwrap(KeyboardLayout.installed(id: "com.apple.keylayout.German"))
        let controlShift = ActivationModifierSet(keys: [.control, .shift])
        XCTAssertNil(KeyBindingAdvisor.warning(for: 0x0E, activation: controlShift, layout: german))
    }
}
