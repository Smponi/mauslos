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

    init(defaults: UserDefaults = .mouseless) {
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
        SettingsMigration.run(defaults: .mouseless)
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

    /// Fresh-install values. The `@AppStorage` declarations below and Settings → "Restore Defaults" both read
    /// them, so a default is written down once.
    enum Default {
        static let pointerSpeed = PointerSpeed.defaultValue
        static let pointerAcceleration = true
        static let hintCharacters = "asdfghjkl"
        /// 30, not lower: Electron apps nest deeply.
        static let hintScanningDepth = 30
        static let gridRightClickModifier = ModifierKey.control
        static let loggingEnabled = false
        static let loggingLevel = LogLevel.info.rawValue
        static let showDebugOverlay = false
        static let scrollSpeed = 5.0
        static let scrollAcceleration = true
        static let scrollAccelerationMax = 3.0
        static let actionModeIncludeSystemMenu = false
        static let actionModeShowHintLabels = true
        static let actionModeIncludeMenuBar = true
        static let hintLabelScale = 0.85
        static let modeEnabled = true
        static let electronAccessibilityEnabled = true
        static let experimentalHeuristicsEnabled = false
        static let animationsEnabled = true
        static let activationMatchPolicy = ActivationMatchPolicy.exact
        static let tapToShowHints = true
        static let activationTapThreshold = ActivationGestureDetector.defaultTapThreshold
    }

    static let shared = UserSettings()

    /// Fresh-install key mapping (physical key codes; labels follow the active layout via `KeyCodeHelper`).
    static let defaultKeyMapping: [UInt16: MouseAction] = [
        0x04: .moveLeft, 0x26: .moveDown, 0x28: .moveUp, 0x25: .moveRight, // H J K L (vim)
        0x31: .click, 0x0C: .click, // Space, Q
        0x0E: .rightClick, // E
        0x0B: .scrollUp, 0x09: .scrollDown, // B, V
        0x00: .actionMode, // A
        0x03: .hintMode, // F
        0x05: .gridMode, // G
        0x01: .scrollMode, // S
    ]

    // --- Einstellungen ---
    /// Points per second (ADR 0009). Migration v3 converts the old `cursorSpeed` (points per 16-ms tick).
    @AppStorage("pointerSpeed", store: .mouseless) var pointerSpeed = Default.pointerSpeed
    @AppStorage("pointerAcceleration", store: .mouseless) var pointerAcceleration = Default.pointerAcceleration
    @AppStorage("hintCharacters", store: .mouseless) var hintCharacters = Default.hintCharacters

    @AppStorage("hintScanningDepth", store: .mouseless) var hintScanningDepth = Default.hintScanningDepth

    /// Grid Mode Settings
    @AppStorage("gridRightClickModifier", store: .mouseless) var gridRightClickModifierRaw: Int = Default
        .gridRightClickModifier.rawValue

    // Logging Settings (opt-in)
    @AppStorage("loggingEnabled", store: .mouseless) var loggingEnabled = Default.loggingEnabled
    @AppStorage("loggingLevel", store: .mouseless) var loggingLevel: Int = Default.loggingLevel
    @AppStorage("showDebugOverlay", store: .mouseless) var showDebugOverlay = Default.showDebugOverlay

    // Scroll Settings
    @AppStorage("scrollSpeed", store: .mouseless) var scrollSpeed = Default.scrollSpeed
    @AppStorage("scrollAcceleration", store: .mouseless) var scrollAcceleration = Default.scrollAcceleration
    @AppStorage("scrollAccelerationMax", store: .mouseless) var scrollAccelerationMax = Default.scrollAccelerationMax

    /// Action Mode Settings
    @AppStorage("actionModeIncludeSystemMenu", store: .mouseless) var actionModeIncludeSystemMenu = Default
        .actionModeIncludeSystemMenu
    @AppStorage("actionModeShowHintLabels", store: .mouseless) var actionModeShowHintLabels = Default
        .actionModeShowHintLabels
    @AppStorage("actionModeIncludeMenuBar", store: .mouseless) var actionModeIncludeMenuBar = Default
        .actionModeIncludeMenuBar

    /// Hint Label Settings
    @AppStorage("hintLabelScale", store: .mouseless) var hintLabelScale = Default.hintLabelScale

    // Mode Enable/Disable
    @AppStorage("hintModeEnabled", store: .mouseless) var hintModeEnabled = Default.modeEnabled
    @AppStorage("gridModeEnabled", store: .mouseless) var gridModeEnabled = Default.modeEnabled
    @AppStorage("actionModeEnabled", store: .mouseless) var actionModeEnabled = Default.modeEnabled
    @AppStorage("scrollModeEnabled", store: .mouseless) var scrollModeEnabled = Default.modeEnabled

    // Electron/Chromium Support
    // Enables AXManualAccessibility for Electron apps (VS Code, Discord, etc.)
    // See: https://www.electronjs.org/docs/latest/tutorial/accessibility
    @AppStorage("electronAccessibilityEnabled", store: .mouseless) var electronAccessibilityEnabled = Default
        .electronAccessibilityEnabled

    /// Experimental Heuristics for poorly-accessible apps (Obsidian, etc.)
    /// Detects clickable elements via size/DOM patterns when standard AX fails
    @AppStorage("experimentalHeuristicsEnabled", store: .mouseless) var experimentalHeuristicsEnabled = Default
        .experimentalHeuristicsEnabled

    /// Animations
    @AppStorage("animationsEnabled", store: .mouseless) var animationsEnabled = Default.animationsEnabled

    // Activation (ADR 0008)
    @AppStorage(
        SettingsMigration.Key.activationMatchPolicy,
        store: .mouseless
    ) var activationMatchPolicy: ActivationMatchPolicy = Default.activationMatchPolicy
    @AppStorage("tapActivationShowsHints", store: .mouseless) var tapToShowHints = Default.tapToShowHints
    @AppStorage("activationTapThreshold", store: .mouseless) var activationTapThreshold = Default
        .activationTapThreshold
    /// One-time "activation changed" notice for upgraded installs (`SettingsMigration` v2); empty when none.
    @AppStorage(SettingsMigration.Key.activationChangeNotice, store: .mouseless) var activationChangeNoticeRaw = ""

    /// Persisted first-run state; set when the setup guide finishes (or for pre-existing installs by migration).
    @AppStorage(SettingsMigration.Key.onboardingCompleted, store: .mouseless) var onboardingCompleted = false

    @Published var keyMapping: [UInt16: MouseAction] = [:]
    @Published var activationModifiers: ActivationModifierSet = .default
    @Published var modeClickConfig: ModeClickConfig = .default
    @Published var vimModeConfig: VIMModeConfig = .default

    var gridRightClickModifier: ModifierKey {
        ModifierKey(rawValue: gridRightClickModifierRaw) ?? .control
    }

    var activationModifierFlags: CGEventFlags {
        activationModifiers.cgEventFlags
    }

    var vimModeEnabled: Bool {
        vimModeConfig.enabled
    }

    var pendingActivationChangeNotice: ActivationChangeNotice? {
        ActivationChangeNotice(rawValue: activationChangeNoticeRaw)
    }

    var dragModeModifierFlags: CGEventFlags {
        CGEventFlags(rawValue: modeClickConfig.dragModeModifiers)
    }

    /// Helpers
    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }

    /// Layout-aware label of the lowest bound key code for `action`, or nil when the action has no binding.
    func boundKeyLabel(for action: MouseAction) -> String? {
        keys(for: action).first.map { KeyCodeHelper.character(for: $0) }
    }

    func updateActivationModifiers(_ activationModifiers: ActivationModifierSet) {
        let sanitized = activationModifiers.sanitized
        self.activationModifiers = sanitized
        activationModifiersRaw = Int(sanitized.rawValue)
        activationSideRaw = sanitized.side.rawValue
    }

    func dismissActivationChangeNotice() {
        activationChangeNoticeRaw = ""
    }

    // MARK: - Key Bindings

    func keys(for action: MouseAction) -> [UInt16] {
        KeyMapEditor.keys(for: action, in: keyMapping)
    }

    /// Adds `keyCode` to `action` and takes it from any previous owner. The UI confirms conflicts first.
    func assignKey(_ keyCode: UInt16, to action: MouseAction) {
        applyMapping(KeyMapEditor.assigning(keyCode, to: action, in: keyMapping))
    }

    func removeKey(_ keyCode: UInt16) {
        applyMapping(KeyMapEditor.removing(keyCode, from: keyMapping))
    }

    func resetKeybindings(for action: MouseAction) {
        applyMapping(KeyMapEditor.resetting(action, in: keyMapping, defaults: Self.defaultKeyMapping))
    }

    func resetAllKeybindings() {
        applyMapping(Self.defaultKeyMapping)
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
    @AppStorage("keyMapping", store: .mouseless) private var keyMappingData = Data()
    @AppStorage(SettingsMigration.Key.activationFlags, store: .mouseless) private var activationModifiersRaw = 0
    @AppStorage(SettingsMigration.Key.activationSide, store: .mouseless) private var activationSideRaw = ModifierSide
        .either.rawValue

    /// Click Configuration
    @AppStorage("modeClickConfigData", store: .mouseless) private var modeClickConfigData = Data()

    /// VIM Mode Settings
    private let vimModeConfigStore: any VIMModeConfigStoring

    private func applyMapping(_ mapping: [UInt16: MouseAction]) {
        guard mapping != keyMapping else {
            return
        }
        keyMapping = mapping
        saveMapping()
        logInfo(.settings, "Key mapping updated: \(mapping.count) bindings")
    }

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

    /// Legacy `selectedModifier` values were folded into these keys by `SettingsMigration` v2.
    private func loadActivationModifiers() {
        guard activationModifiersRaw != 0 else {
            updateActivationModifiers(.default)
            return
        }
        let side = ModifierSide(rawValue: activationSideRaw) ?? .either
        activationModifiers = ActivationModifierSet(rawValue: UInt64(activationModifiersRaw), side: side).sanitized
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
}
