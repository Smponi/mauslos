//
//  UserSettings.swift
//  mouseless
//
//  Persistent user-facing configuration.
//

import Combine
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - VIMModeConfigStoring

protocol VIMModeConfigStoring: AnyObject {
    func load() -> Data?
    func save(_ data: Data)
}

// MARK: - UserDefaultsVIMModeConfigStore

final class UserDefaultsVIMModeConfigStore: VIMModeConfigStoring {
    // MARK: - Lifecycle

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Internal

    func load() -> Data? {
        defaults.data(forKey: key)
    }

    func save(_ data: Data) {
        defaults.set(data, forKey: key)
    }

    // MARK: - Private

    private let defaults: UserDefaults
    private let key = "vimModeConfigData"
}

// MARK: - UserSettings

class UserSettings: ObservableObject, SettingsProviding {
    // MARK: - Lifecycle

    init(vimModeConfigStore: any VIMModeConfigStoring = UserDefaultsVIMModeConfigStore()) {
        self.vimModeConfigStore = vimModeConfigStore
        SettingsMigration.run(defaults: .standard)
        loadActivationModifiers()
        loadMapping()
        loadModeClickConfig()
        loadVIMModeConfig()
    }

    // MARK: - Internal

    enum ClickConfigMode: String, CaseIterable, Identifiable {
        case normal = "Normal Mode"
        case grid = "Grid Mode"
        case hint = "Hint Mode"

        // MARK: - Internal

        var id: String {
            rawValue
        }
    }

    static let shared = UserSettings()

    /// Fresh-install key mapping (physical key codes; labels follow the active layout only in Paket 02).
    static let defaultKeyMapping: [UInt16: MouseAction] = [
        0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x1F: .moveRight, // Y U I O
        0x31: .click, 0x0C: .click, // Space, Q
        0x0E: .rightClick, // E
        0x0B: .scrollUp, 0x09: .scrollDown, // B, V
        0x00: .actionMode, // A
        0x03: .hintMode, // F
        0x05: .gridMode, // G
        0x01: .scrollMode, // S
    ]

    // --- Einstellungen ---
    @AppStorage("cursorSpeed") var cursorSpeed = 20.0
    @AppStorage("hintCharacters") var hintCharacters = "asdfghjkl"

    /// Hint Tiefe (30 default wegen Electron-Apps mit tiefer Verschachtelung)
    @AppStorage("hintScanningDepth") var hintScanningDepth = 30

    /// Grid Mode Settings
    @AppStorage("gridRightClickModifier") var gridRightClickModifierRaw: Int = ModifierKey.shift.rawValue

    // Logging Settings (opt-in)
    @AppStorage("loggingEnabled") var loggingEnabled = false
    @AppStorage("loggingLevel") var loggingLevel: Int = LogLevel.info.rawValue
    @AppStorage("showDebugOverlay") var showDebugOverlay = false

    // Scroll Settings
    @AppStorage("scrollSpeed") var scrollSpeed = 5.0
    @AppStorage("scrollAcceleration") var scrollAcceleration = true
    @AppStorage("scrollAccelerationMax") var scrollAccelerationMax = 3.0

    // Action Mode Settings
    @AppStorage("actionModeIncludeSystemMenu") var actionModeIncludeSystemMenu = false
    @AppStorage("actionModeShowHintLabels") var actionModeShowHintLabels = true
    @AppStorage("actionModeIncludeMenuBar") var actionModeIncludeMenuBar = true

    /// Hint Label Settings
    @AppStorage("hintLabelScale") var hintLabelScale = 0.85

    // Mode Enable/Disable
    @AppStorage("hintModeEnabled") var hintModeEnabled = true
    @AppStorage("gridModeEnabled") var gridModeEnabled = true
    @AppStorage("actionModeEnabled") var actionModeEnabled = true
    @AppStorage("scrollModeEnabled") var scrollModeEnabled = true

    // Electron/Chromium Support
    // Enables AXManualAccessibility for Electron apps (VS Code, Discord, etc.)
    // See: https://www.electronjs.org/docs/latest/tutorial/accessibility
    @AppStorage("electronAccessibilityEnabled") var electronAccessibilityEnabled = true

    /// Experimental Heuristics for poorly-accessible apps (Obsidian, etc.)
    /// Detects clickable elements via size/DOM patterns when standard AX fails
    @AppStorage("experimentalHeuristicsEnabled") var experimentalHeuristicsEnabled = false

    /// Animations
    @AppStorage("animationsEnabled") var animationsEnabled = true

    /// Persisted first-run state; set when the setup guide finishes (or for pre-existing installs by migration).
    @AppStorage(SettingsMigration.Key.onboardingCompleted) var onboardingCompleted = false

    @Published var keyMapping: [UInt16: MouseAction] = [:]
    @Published var activationModifiers: ActivationModifierSet = .default
    @Published var modeClickConfig: ModeClickConfig = .default
    @Published var vimModeConfig: VIMModeConfig = .default

    var gridRightClickModifier: ModifierKey {
        ModifierKey(rawValue: gridRightClickModifierRaw) ?? .shift
    }

    var activationModifierFlags: CGEventFlags {
        activationModifiers.cgEventFlags
    }

    var vimModeEnabled: Bool {
        vimModeConfig.enabled
    }

    var dragModeModifierFlags: CGEventFlags {
        CGEventFlags(rawValue: modeClickConfig.dragModeModifiers)
    }

    /// Helpers
    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }

    func keyLabel(for action: MouseAction) -> String {
        boundKeyLabel(for: action) ?? "?"
    }

    /// Layout-aware label of the lowest bound key code for `action`, or nil when the action has no binding.
    func boundKeyLabel(for action: MouseAction) -> String? {
        keyMapping.filter { $0.value == action }.keys.min().map { KeyCodeHelper.character(for: $0) }
    }

    func updateActivationModifiers(_ activationModifiers: ActivationModifierSet) {
        let sanitized = activationModifiers.sanitized
        self.activationModifiers = sanitized
        activationModifiersRaw = Int(sanitized.rawValue)
        selectedModifierRaw = sanitized.keys.first?.rawValue ?? ModifierKey.option.rawValue
    }

    // --- Persistence Fix ---

    func updateKeybinding(action: MouseAction, keyCode: UInt16) {
        // 1. Altes Binding löschen (damit keine Konflikte entstehen)
        var newMapping = keyMapping.filter { $0.value != action }

        // 2. Neues setzen
        newMapping[keyCode] = action

        // 3. Zuweisen (löst UI Update aus)
        keyMapping = newMapping

        // 4. SPEICHERN!
        saveMapping()

        logInfo(.settings, "Keybinding: \(action.label) -> \(keyCode)")
    }

    // MARK: - Click Configuration Helpers

    func saveModeClickConfig() {
        if let encoded = try? JSONEncoder().encode(modeClickConfig) {
            modeClickConfigData = encoded
        }
    }

    func updateClickConfig(mode: ClickConfigMode, keyCode: UInt16, config: ClickActionConfig) {
        switch mode {
        case .normal:
            modeClickConfig.normalMode[keyCode] = config
        case .grid:
            modeClickConfig.gridMode[keyCode] = config
        case .hint:
            modeClickConfig.hintMode[keyCode] = config
        }
        saveModeClickConfig()
    }

    func removeClickConfig(mode: ClickConfigMode, keyCode: UInt16) {
        switch mode {
        case .normal:
            modeClickConfig.normalMode.removeValue(forKey: keyCode)
        case .grid:
            modeClickConfig.gridMode.removeValue(forKey: keyCode)
        case .hint:
            modeClickConfig.hintMode.removeValue(forKey: keyCode)
        }
        saveModeClickConfig()
    }

    // MARK: - Drag Mode Configuration

    func updateDragModeModifiers(_ modifiers: UInt64) {
        modeClickConfig.dragModeModifiers = modifiers
        saveModeClickConfig()
    }

    // MARK: - VIM Mode Configuration

    func saveVIMModeConfig() {
        if let encoded = try? JSONEncoder().encode(vimModeConfig) {
            vimModeConfigStore.save(encoded)
        }
    }

    func updateVIMEnabled(_ enabled: Bool) {
        vimModeConfig.enabled = enabled
        saveVIMModeConfig()
    }

    func updateVIMExitTarget(_ target: VIMExitTarget) {
        vimModeConfig.exitModeTarget = target
        saveVIMModeConfig()
    }

    func updateVIMLeaderTimeout(_ timeout: TimeInterval) {
        vimModeConfig.leaderTimeout = timeout
        saveVIMModeConfig()
    }

    func updateVIMIndicatorEnabled(_ enabled: Bool) {
        vimModeConfig.indicatorEnabled = enabled
        saveVIMModeConfig()
    }

    func updateVIMIndicatorPosition(_ position: VIMIndicatorPosition) {
        vimModeConfig.indicatorPosition = position
        saveVIMModeConfig()
    }

    func addVIMAutoInsertApp(_ bundleID: String) {
        vimModeConfig.autoInsertBundleIDs.insert(bundleID)
        saveVIMModeConfig()
    }

    func removeVIMAutoInsertApp(_ bundleID: String) {
        vimModeConfig.autoInsertBundleIDs.remove(bundleID)
        saveVIMModeConfig()
    }

    func updateVIMLeaderKey(_ keyCode: UInt16) {
        vimModeConfig.leaderKey = keyCode
        saveVIMModeConfig()
    }

    func updateVIMLeaderSequences(_ sequences: [LeaderAction: VIMAction]) {
        vimModeConfig.leaderSequences = sequences
        saveVIMModeConfig()
    }

    func addVIMLeaderSequence(_ action: LeaderAction, vimAction: VIMAction) {
        vimModeConfig.leaderSequences[action] = vimAction
        saveVIMModeConfig()
    }

    func removeVIMLeaderSequence(_ action: LeaderAction) {
        vimModeConfig.leaderSequences.removeValue(forKey: action)
        saveVIMModeConfig()
    }

    // MARK: - Private

    /// Key Mapping Data
    @AppStorage("keyMapping") private var keyMappingData = Data()
    @AppStorage("activationModifierFlags") private var activationModifiersRaw = 0
    @AppStorage("selectedModifier") private var selectedModifierRaw: Int = ModifierKey.option.rawValue

    /// Click Configuration
    @AppStorage("modeClickConfigData") private var modeClickConfigData = Data()

    /// VIM Mode Settings
    private let vimModeConfigStore: any VIMModeConfigStoring

    private func saveMapping() {
        if let encoded = try? JSONEncoder().encode(keyMapping) {
            keyMappingData = encoded
        }
    }

    private func loadMapping() {
        if let decoded = try? JSONDecoder().decode([UInt16: MouseAction].self, from: keyMappingData), !decoded.isEmpty {
            keyMapping = decoded
        } else {
            keyMapping = Self.defaultKeyMapping
            saveMapping()
        }
    }

    private func loadActivationModifiers() {
        let storedSelection = ActivationModifierSet(rawValue: UInt64(activationModifiersRaw)).sanitized
        if activationModifiersRaw != 0 {
            activationModifiers = storedSelection
            return
        }

        if let legacyModifier = ModifierKey(rawValue: selectedModifierRaw) {
            let migratedSelection = ActivationModifierSet(keys: [legacyModifier])
            updateActivationModifiers(migratedSelection)
            return
        }

        updateActivationModifiers(.default)
    }

    private func loadModeClickConfig() {
        if let decoded = try? JSONDecoder().decode(ModeClickConfig.self, from: modeClickConfigData) {
            modeClickConfig = decoded
        } else {
            modeClickConfig = .default
            saveModeClickConfig()
        }
    }

    private func loadVIMModeConfig() {
        if let data = vimModeConfigStore.load(),
           let decoded = try? JSONDecoder().decode(VIMModeConfig.self, from: data) {
            vimModeConfig = decoded
        } else {
            vimModeConfig = .default
        }
    }

    /// Simple Mapping Helper
    private func keyCodeToString(_ code: UInt16) -> String {
        switch code {
        case 0x1D: "0"
        case 0x12: "1"
        case 0x13: "2"
        case 0x14: "3"
        case 0x15: "4"
        case 0x17: "5"
        case 0x16: "6"
        case 0x1A: "7"
        case 0x1C: "8"
        case 0x19: "9"
        case 0x00: "A"
        case 0x0B: "B"
        case 0x08: "C"
        case 0x02: "D"
        case 0x0E: "E"
        case 0x03: "F"
        case 0x05: "G"
        case 0x04: "H"
        case 0x22: "I"
        case 0x26: "J"
        case 0x28: "K"
        case 0x25: "L"
        case 0x2E: "M"
        case 0x2D: "N"
        case 0x1F: "O"
        case 0x23: "P"
        case 0x0C: "Q"
        case 0x0F: "R"
        case 0x01: "S"
        case 0x11: "T"
        case 0x20: "U"
        case 0x09: "V"
        case 0x0D: "W"
        case 0x07: "X"
        case 0x10: "Y"
        case 0x06: "Z"
        case 0x31: "Space"
        case 0x24: "Enter"
        case 0x33: "Bksp"
        case 0x30: "Tab"
        case 0x35: "Esc"
        default: String(format: "#%02X", code)
        }
    }
}
