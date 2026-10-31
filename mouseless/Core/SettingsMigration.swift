//
//  SettingsMigration.swift
//  mouseless
//
//  One-time upgrades of persisted settings. Runs before UserSettings loads its values.
//

import Foundation

enum SettingsMigration {
    // MARK: - Internal

    enum Key {
        static let version = "settingsMigrationVersion"
        static let showDebugOverlay = "showDebugOverlay"
        static let keyMapping = "keyMapping"
        static let onboardingCompleted = "onboardingCompleted"
    }

    static let currentVersion = 1

    /// Mode bindings introduced in v1. Added to existing mappings only where key and action are both unused.
    static let introducedModeBindings: [(keyCode: UInt16, action: MouseAction)] = [
        (0x03, .hintMode), // F
        (0x05, .gridMode), // G
        (0x01, .scrollMode), // S
    ]

    static func run(defaults: UserDefaults) {
        let storedVersion = defaults.integer(forKey: Key.version)
        guard storedVersion < currentVersion else {
            return
        }
        if storedVersion < 1 {
            migrateToVersion1(defaults: defaults)
        }
        defaults.set(currentVersion, forKey: Key.version)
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
        logInfo(.settings, "Migrated key mapping: added \(migrated.count - mapping.count) mode bindings")
    }
}
