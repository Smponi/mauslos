//
//  SettingsMigration.swift
//  mouseless
//
//  One-time upgrades of persisted settings. Runs before UserSettings loads its values.
//  Never log here: the logger reads `UserSettings.shared`, which is still initializing (recursive dispatch_once
//  crash on launch).
//

import Foundation

// MARK: - ActivationChangeNotice

/// What the one-time notice after migration v2 tells an upgraded user.
enum ActivationChangeNotice: String {
    /// Stored activation was plain ⌥ (code default or chosen — indistinguishable): now right ⌥ only.
    case movedToRightOption
    /// Any other activation: kept, now matched exactly.
    case exactMatching
}

// MARK: - SettingsMigration

enum SettingsMigration {
    // MARK: - Internal

    enum Key {
        static let version = "settingsMigrationVersion"
        static let showDebugOverlay = "showDebugOverlay"
        static let keyMapping = "keyMapping"
        static let onboardingCompleted = "onboardingCompleted"
        static let activationFlags = "activationModifierFlags"
        static let activationSide = "activationModifierSide"
        static let activationMatchPolicy = "activationMatchPolicy"
        static let activationChangeNotice = "activationChangeNotice"
        /// Set once the launch HUD for `activationChangeNotice` was shown; the menu bar card stays until dismissed.
        static let activationChangeAnnounced = "activationChangeAnnounced"
        /// Pre-multi-modifier single choice; folded into `activationFlags` by v2.
        static let legacySelectedModifier = "selectedModifier"
        /// Points per 16-ms tick; replaced by `pointerSpeed` (points per second) in v3.
        static let legacyCursorSpeed = "cursorSpeed"
        static let pointerSpeed = "pointerSpeed"
    }

    static let currentVersion = 4

    /// Mode bindings introduced in v1. Added to existing mappings only where key and action are both unused.
    static let introducedModeBindings: [(keyCode: UInt16, action: MouseAction)] = [
        (0x03, .hintMode), // F
        (0x05, .gridMode), // G
        (0x01, .scrollMode), // S
    ]

    /// v4: pointer movement moved from Y U I O to the vim keys H J K L (same shape, home row).
    static let movedMovementBindings: [(old: UInt16, new: UInt16, action: MouseAction)] = [
        (0x10, 0x04, .moveLeft), // Y → H
        (0x20, 0x26, .moveDown), // U → J
        (0x22, 0x28, .moveUp), // I → K
        (0x1F, 0x25, .moveRight), // O → L
    ]

    static func run(defaults: UserDefaults) {
        let storedVersion = defaults.integer(forKey: Key.version)
        guard storedVersion < currentVersion else {
            return
        }
        if storedVersion < 1 {
            migrateToVersion1(defaults: defaults)
        }
        if storedVersion < 2 {
            migrateToVersion2(defaults: defaults)
        }
        if storedVersion < 3 {
            migrateToVersion3(defaults: defaults)
        }
        if storedVersion < 4 {
            migrateToVersion4(defaults: defaults)
        }
        defaults.set(currentVersion, forKey: Key.version)
    }

    /// All four old movement bindings move together, and only when H J K L are free; a mapping the user changed
    /// there stays as it is.
    static func movingMovementToVimKeys(in mapping: [UInt16: MouseAction]) -> [UInt16: MouseAction] {
        let untouched = movedMovementBindings.allSatisfy { mapping[$0.old] == $0.action && mapping[$0.new] == nil }
        guard untouched else {
            return mapping
        }
        var result = mapping
        for binding in movedMovementBindings {
            result[binding.old] = nil
            result[binding.new] = binding.action
        }
        return result
    }

    static func addingIntroducedModeBindings(to mapping: [UInt16: MouseAction]) -> [UInt16: MouseAction] {
        var result = mapping
        for binding in introducedModeBindings {
            let keyIsFree = result[binding.keyCode] == nil
            let actionIsUnbound = !result.values.contains(binding.action)
            if keyIsFree, actionIsUnbound {
                result[binding.keyCode] = binding.action
            }
        }
        return result
    }

    // MARK: - Private

    private static func migrateToVersion1(defaults: UserDefaults) {
        // @AppStorage never writes its default, so an absent value means the user never touched the toggle.
        if defaults.object(forKey: Key.showDebugOverlay) == nil {
            defaults.set(false, forKey: Key.showDebugOverlay)
        }

        guard let data = defaults.data(forKey: Key.keyMapping),
              let mapping = try? JSONDecoder().decode([UInt16: MouseAction].self, from: data),
              !mapping.isEmpty
        else {
            return
        }

        // A stored mapping means an existing install: it already went through the old first run.
        if defaults.object(forKey: Key.onboardingCompleted) == nil {
            defaults.set(true, forKey: Key.onboardingCompleted)
        }

        let migrated = addingIntroducedModeBindings(to: mapping)
        guard migrated != mapping, let encoded = try? JSONEncoder().encode(migrated) else {
            return
        }
        defaults.set(encoded, forKey: Key.keyMapping)
    }

    /// Activation model v2 (ADR 0008). Every install switches to exact matching (the `activationMatchPolicy`
    /// default). A stored plain ⌥ cannot be told apart from the old code default — `loadActivationModifiers` wrote
    /// it on first launch — so it moves to right ⌥: same key family, left ⌥ types again. Everything else is kept.
    private static func migrateToVersion2(defaults: UserDefaults) {
        let storedFlags = defaults.integer(forKey: Key.activationFlags)
        let legacyFlags = defaults.object(forKey: Key.legacySelectedModifier) as? Int ?? 0
        let hasMapping = defaults.data(forKey: Key.keyMapping) != nil
        defaults.removeObject(forKey: Key.legacySelectedModifier)

        let knownFlags = storedFlags != 0 ? storedFlags : legacyFlags
        guard knownFlags != 0 || hasMapping else {
            return // fresh install: UserSettings stores the new default
        }
        // An install with a mapping but no stored activation ran on the old ⌥ code default.
        let flags = knownFlags != 0 ? knownFlags : ModifierKey.option.rawValue
        defaults.set(flags, forKey: Key.activationFlags)

        let notice: ActivationChangeNotice
        if flags == ModifierKey.option.rawValue, defaults.object(forKey: Key.activationSide) == nil {
            defaults.set(ModifierSide.right.rawValue, forKey: Key.activationSide)
            notice = .movedToRightOption
        } else {
            if defaults.object(forKey: Key.activationSide) == nil {
                defaults.set(ModifierSide.either.rawValue, forKey: Key.activationSide)
            }
            notice = .exactMatching
        }
        // Users who have not finished the setup guide see the new model there instead.
        if defaults.bool(forKey: Key.onboardingCompleted) {
            defaults.set(notice.rawValue, forKey: Key.activationChangeNotice)
        }
    }

    /// Motion engine (ADR 0009): speed is points per second, not per timer tick. A stored slider value keeps its
    /// proportion (default 20 → 1 250 pt/s); an untouched default stays absent and picks up the new default.
    private static func migrateToVersion3(defaults: UserDefaults) {
        guard let legacy = defaults.object(forKey: Key.legacyCursorSpeed) as? Double else {
            return
        }
        defaults.removeObject(forKey: Key.legacyCursorSpeed)
        if defaults.object(forKey: Key.pointerSpeed) == nil {
            defaults.set(PointerSpeed.converted(fromLegacyCursorSpeed: legacy), forKey: Key.pointerSpeed)
        }
    }

    private static func migrateToVersion4(defaults: UserDefaults) {
        guard let data = defaults.data(forKey: Key.keyMapping),
              let mapping = try? JSONDecoder().decode([UInt16: MouseAction].self, from: data)
        else {
            return // fresh install: UserSettings stores the new default
        }
        let migrated = movingMovementToVimKeys(in: mapping)
        guard migrated != mapping, let encoded = try? JSONEncoder().encode(migrated) else {
            return
        }
        defaults.set(encoded, forKey: Key.keyMapping)
    }
}
