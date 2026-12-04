import Foundation
@testable import mouseless
import XCTest

final class SettingsMigrationTests: XCTestCase {
    // MARK: - Internal

    override func setUpWithError() throws {
        try super.setUpWithError()
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testFreshInstallTurnsDebugOverlayOffAndLeavesOnboardingPending() {
        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.object(forKey: SettingsMigration.Key.showDebugOverlay) as? Bool, false)
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.onboardingCompleted))
        XCTAssertNil(defaults.data(forKey: SettingsMigration.Key.keyMapping))
        XCTAssertEqual(defaults.integer(forKey: SettingsMigration.Key.version), SettingsMigration.currentVersion)
    }

    func testExplicitDebugOverlayChoiceIsKept() {
        defaults.set(true, forKey: SettingsMigration.Key.showDebugOverlay)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.object(forKey: SettingsMigration.Key.showDebugOverlay) as? Bool, true)
    }

    func testExistingMappingGainsModeBindingsOnlyOnFreeKeys() throws {
        // F already used by the user; grid bound elsewhere; scroll unbound and S free.
        let legacy: [UInt16: MouseAction] = [
            0x03: .click,
            0x2D: .gridMode,
            0x10: .moveLeft,
        ]
        try store(legacy)

        SettingsMigration.run(defaults: defaults)

        let migrated = try loadMapping()
        XCTAssertEqual(migrated[0x03], .click, "User's F binding must survive")
        XCTAssertEqual(migrated[0x05], nil, "Grid already bound; G stays free")
        XCTAssertEqual(migrated[0x2D], .gridMode)
        XCTAssertEqual(migrated[0x01], .scrollMode)
        XCTAssertFalse(migrated.values.contains(.hintMode), "Hint's default key is taken; never steal it")
        XCTAssertEqual(defaults.object(forKey: SettingsMigration.Key.onboardingCompleted) as? Bool, true)
    }

    func testMigrationRunsOnlyOnce() throws {
        try store([0x10: .moveLeft])
        SettingsMigration.run(defaults: defaults)

        // User removes the added binding afterwards; a later launch must not re-add it.
        var edited = try loadMapping()
        edited[0x03] = nil
        try store(edited)
        SettingsMigration.run(defaults: defaults)

        XCTAssertNil(try loadMapping()[0x03])
    }

    func testFreshDefaultsBindAllPrimaryModes() {
        let actions = Set(UserSettings.defaultKeyMapping.values)
        for action in [MouseAction.hintMode, .gridMode, .scrollMode, .actionMode] {
            XCTAssertTrue(actions.contains(action), "\(action) must be reachable without Settings")
        }
        XCTAssertEqual(
            SettingsMigration.addingIntroducedModeBindings(to: UserSettings.defaultKeyMapping),
            UserSettings.defaultKeyMapping
        )
    }

    // MARK: Version 2 — activation model

    func testFreshInstallGetsNoActivationWritesAndNoNotice() {
        SettingsMigration.run(defaults: defaults)

        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.activationFlags), "UserSettings stores right ⌥")
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.activationChangeNotice))
    }

    func testStoredPlainOptionMovesToRightOptionWithNotice() throws {
        try store([0x10: .moveLeft])
        defaults.set(ModifierKey.option.rawValue, forKey: SettingsMigration.Key.activationFlags)
        defaults.set(ModifierKey.option.rawValue, forKey: SettingsMigration.Key.legacySelectedModifier)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.integer(forKey: SettingsMigration.Key.activationFlags), ModifierKey.option.rawValue)
        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.right.rawValue)
        XCTAssertEqual(
            defaults.string(forKey: SettingsMigration.Key.activationChangeNotice),
            ActivationChangeNotice.movedToRightOption.rawValue
        )
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.legacySelectedModifier))
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.activationMatchPolicy), "exact is the default")
    }

    func testChosenCombinationIsKeptAndOnlyMatchedExactly() throws {
        try store([0x10: .moveLeft])
        let controlOption = ModifierKey.control.rawValue | ModifierKey.option.rawValue
        defaults.set(controlOption, forKey: SettingsMigration.Key.activationFlags)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.integer(forKey: SettingsMigration.Key.activationFlags), controlOption)
        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.either.rawValue)
        XCTAssertEqual(
            defaults.string(forKey: SettingsMigration.Key.activationChangeNotice),
            ActivationChangeNotice.exactMatching.rawValue
        )
    }

    func testLegacySingleModifierIsFoldedIn() throws {
        try store([0x10: .moveLeft])
        defaults.set(ModifierKey.command.rawValue, forKey: SettingsMigration.Key.legacySelectedModifier)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.integer(forKey: SettingsMigration.Key.activationFlags), ModifierKey.command.rawValue)
        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.either.rawValue)
    }

    func testMappingWithoutStoredActivationRanOnOptionDefault() throws {
        try store([0x10: .moveLeft])

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.integer(forKey: SettingsMigration.Key.activationFlags), ModifierKey.option.rawValue)
        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.right.rawValue)
    }

    func testUnfinishedSetupGetsNoNotice() {
        defaults.set(ModifierKey.option.rawValue, forKey: SettingsMigration.Key.activationFlags)
        defaults.set(1, forKey: SettingsMigration.Key.version)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.right.rawValue)
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.activationChangeNotice))
    }

    func testStoredCursorSpeedBecomesPointsPerSecond() {
        defaults.set(2, forKey: SettingsMigration.Key.version)
        defaults.set(32.0, forKey: SettingsMigration.Key.legacyCursorSpeed)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.double(forKey: SettingsMigration.Key.pointerSpeed), 2000)
        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.legacyCursorSpeed))
    }

    func testUntouchedCursorSpeedPicksUpTheNewDefault() {
        defaults.set(2, forKey: SettingsMigration.Key.version)

        SettingsMigration.run(defaults: defaults)

        XCTAssertNil(defaults.object(forKey: SettingsMigration.Key.pointerSpeed))
    }

    func testExplicitSideIsNeverOverwritten() throws {
        try store([0x10: .moveLeft])
        defaults.set(ModifierKey.option.rawValue, forKey: SettingsMigration.Key.activationFlags)
        defaults.set(ModifierSide.left.rawValue, forKey: SettingsMigration.Key.activationSide)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsMigration.Key.activationSide), ModifierSide.left.rawValue)
    }

    func testUntouchedMovementKeysMoveToVimKeys() throws {
        defaults.set(3, forKey: SettingsMigration.Key.version)
        try store([0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x1F: .moveRight, 0x03: .hintMode])

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(
            try loadMapping(),
            [0x04: .moveLeft, 0x26: .moveDown, 0x28: .moveUp, 0x25: .moveRight, 0x03: .hintMode]
        )
    }

    func testMovementStaysWhenAVimKeyIsTaken() throws {
        defaults.set(3, forKey: SettingsMigration.Key.version)
        let mapping: [UInt16: MouseAction] = [
            0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x1F: .moveRight, 0x28: .click,
        ]
        try store(mapping)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(try loadMapping(), mapping, "the user's K binding wins; no half-moved cluster")
    }

    func testReboundMovementStaysWhereTheUserPutIt() throws {
        defaults.set(3, forKey: SettingsMigration.Key.version)
        let mapping: [UInt16: MouseAction] = [0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x7C: .moveRight]
        try store(mapping)

        SettingsMigration.run(defaults: defaults)

        XCTAssertEqual(try loadMapping(), mapping)
    }

    @MainActor
    func testFreshDefaultsMoveWithVimKeys() {
        XCTAssertEqual(UserSettings.defaultKeyMapping[0x04], .moveLeft)
        XCTAssertEqual(UserSettings.defaultKeyMapping[0x26], .moveDown)
        XCTAssertEqual(UserSettings.defaultKeyMapping[0x28], .moveUp)
        XCTAssertEqual(UserSettings.defaultKeyMapping[0x25], .moveRight)
        XCTAssertNil(UserSettings.defaultKeyMapping[0x10])
    }

    // MARK: - Private

    private let suiteName = "SettingsMigrationTests.\(UUID().uuidString)"
    /// Replaced by an isolated suite in setUp; never written while it is the placeholder.
    private var defaults = UserDefaults()

    private func store(_ mapping: [UInt16: MouseAction]) throws {
        try defaults.set(JSONEncoder().encode(mapping), forKey: SettingsMigration.Key.keyMapping)
    }

    private func loadMapping() throws -> [UInt16: MouseAction] {
        let data = try XCTUnwrap(defaults.data(forKey: SettingsMigration.Key.keyMapping))
        return try JSONDecoder().decode([UInt16: MouseAction].self, from: data)
    }
}
