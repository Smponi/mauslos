//
//  MouseAction.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Combine
import SwiftUI

// MARK: - MouseAction

/// Alle verfügbaren Aktionen
enum MouseAction: String, CaseIterable, Codable, Identifiable {
    case moveUp
    case moveDown
    case moveLeft
    case moveRight
    case click
    case rightClick
    case doubleClick
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case dragToggle
    case hintMode
    case gridMode
    case actionMode
    case scrollMode
    case hintModeDrag // Start Hint Mode in drag mode (mouseDown at cursor)
    case gridModeDrag // Start Grid Mode in drag mode (mouseDown at cursor)

    // MARK: - Internal

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .moveUp: "Move Up"
        case .moveDown: "Move Down"
        case .moveLeft: "Move Left"
        case .moveRight: "Move Right"
        case .click: "Left Click"
        case .rightClick: "Right Click"
        case .doubleClick: "Double Click"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case .scrollLeft: "Scroll Left"
        case .scrollRight: "Scroll Right"
        case .dragToggle: "Toggle Drag"
        case .hintMode: "Hint Mode"
        case .gridMode: "Grid Mode"
        case .actionMode: "Action Mode"
        case .scrollMode: "Scroll Mode"
        case .hintModeDrag: "Hint Mode (Drag)"
        case .gridModeDrag: "Grid Mode (Drag)"
        }
    }
}

// MARK: - ModifierKey

enum ModifierKey: Int, CaseIterable, Identifiable {
    case option = 524_288 // maskAlternate
    case command = 1_048_576 // maskCommand
    case control = 262_144 // maskControl
    case shift = 131_072 // maskShift

    // MARK: - Internal

    var id: Int {
        rawValue
    }

    var label: String {
        switch self {
        case .option: "⌥ Option"
        case .command: "⌘ Command"
        case .control: "⌃ Control"
        case .shift: "⇧ Shift"
        }
    }

    var symbol: String {
        switch self {
        case .option: "⌥"
        case .command: "⌘"
        case .control: "⌃"
        case .shift: "⇧"
        }
    }

    var name: String {
        switch self {
        case .option: "Option"
        case .command: "Command"
        case .control: "Control"
        case .shift: "Shift"
        }
    }

    var flag: CGEventFlags {
        CGEventFlags(rawValue: UInt64(rawValue))
    }
}

// MARK: - ActivationModifierSet

struct ActivationModifierSet: Codable, Equatable {
    // MARK: - Lifecycle

    init(rawValue: UInt64) {
        self.rawValue = rawValue & Self.allowedMask
    }

    init(keys: [ModifierKey]) {
        let limitedKeys = Array(keys.prefix(Self.maximumKeyCount))
        rawValue = limitedKeys.reduce(0) { partialResult, key in
            partialResult | key.flag.rawValue
        }
    }

    // MARK: - Internal

    static let maximumKeyCount = 3
    static let allowedMask = ModifierKey.allCases.reduce(UInt64(0)) { partialResult, key in
        partialResult | key.flag.rawValue
    }

    static let `default` = ActivationModifierSet(keys: [.option])

    let rawValue: UInt64

    var keys: [ModifierKey] {
        ModifierKey.allCases.filter { key in
            rawValue & key.flag.rawValue != 0
        }
    }

    var count: Int {
        keys.count
    }

    var isEmpty: Bool {
        rawValue == 0
    }

    var cgEventFlags: CGEventFlags {
        CGEventFlags(rawValue: rawValue)
    }

    var symbolLabel: String {
        if isEmpty {
            return "None"
        }
        return keys.map(\.symbol).joined(separator: " ")
    }

    var descriptiveLabel: String {
        if isEmpty {
            return "None"
        }
        return keys.map(\.name).joined(separator: " + ")
    }

    var sanitized: ActivationModifierSet {
        let trimmed = Array(keys.prefix(Self.maximumKeyCount))
        if trimmed.isEmpty {
            return .default
        }
        return ActivationModifierSet(keys: trimmed)
    }

    func matches(_ flags: CGEventFlags) -> Bool {
        guard !isEmpty else {
            return false
        }
        return (flags.rawValue & rawValue) == rawValue
    }
}

// MARK: - MouseButton

enum MouseButton: Int, Codable, CaseIterable, Identifiable {
    case left = 0
    case right = 1
    case middle = 2
    case button4 = 3
    case button5 = 4

    // MARK: - Internal

    var id: Int {
        rawValue
    }

    var label: String {
        switch self {
        case .left: "Left Click"
        case .right: "Right Click"
        case .middle: "Middle Click"
        case .button4: "Button 4"
        case .button5: "Button 5"
        }
    }

    var cgButton: CGMouseButton {
        switch self {
        case .left: .left
        case .right: .right
        case .middle: .center
        case .button4,
             .button5: .left
        }
    }

    var eventTypes: (down: CGEventType, up: CGEventType) {
        switch self {
        case .left: (.leftMouseDown, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseUp)
        case .middle,
             .button4,
             .button5: (.otherMouseDown, .otherMouseUp)
        }
    }
}

// MARK: - ClickType

enum ClickType: Int, Codable, CaseIterable, Identifiable {
    case single = 1
    case double = 2
    case triple = 3

    // MARK: - Internal

    var id: Int {
        rawValue
    }

    var label: String {
        switch self {
        case .single: "Single"
        case .double: "Double"
        case .triple: "Triple"
        }
    }
}

// MARK: - ClickActionConfig

struct ClickActionConfig: Codable, Equatable, Identifiable {
    // MARK: - Lifecycle

    init(
        id: UUID = UUID(),
        mouseButton: MouseButton,
        clickType: ClickType,
        intentionalModifiers: UInt64 = 0
    ) {
        self.id = id
        self.mouseButton = mouseButton
        self.clickType = clickType
        self.intentionalModifiers = intentionalModifiers
    }

    // MARK: - Internal

    let id: UUID
    let mouseButton: MouseButton
    let clickType: ClickType
    let intentionalModifiers: UInt64

    var modifierFlags: CGEventFlags {
        CGEventFlags(rawValue: intentionalModifiers)
    }

    var displayName: String {
        var parts: [String] = []

        let flags = CGEventFlags(rawValue: intentionalModifiers)
        if flags.contains(.maskCommand) {
            parts.append("⌘")
        }
        if flags.contains(.maskShift) {
            parts.append("⇧")
        }
        if flags.contains(.maskAlternate) {
            parts.append("⌥")
        }
        if flags.contains(.maskControl) {
            parts.append("⌃")
        }

        if clickType != .single {
            parts.append(clickType.label)
        }
        parts.append(mouseButton.label)

        return parts.joined(separator: " ")
    }
}

// MARK: - ModeClickConfig

struct ModeClickConfig: Codable, Equatable {
    static var `default`: ModeClickConfig {
        var config = ModeClickConfig()

        // Normal mode defaults
        config.normalMode[0x0C] = ClickActionConfig(
            mouseButton: .left,
            clickType: .single
        )
        config.normalMode[0x31] = ClickActionConfig(
            mouseButton: .left,
            clickType: .single
        )
        config.normalMode[0x0E] = ClickActionConfig(
            mouseButton: .right,
            clickType: .single
        )

        // Grid mode defaults
        config.gridMode[0x31] = ClickActionConfig(
            mouseButton: .left,
            clickType: .single
        )
        config.gridMode[0x24] = ClickActionConfig(
            mouseButton: .left,
            clickType: .single
        )

        // Hint mode defaults
        config.hintMode[0x31] = ClickActionConfig(
            mouseButton: .left,
            clickType: .single
        )

        return config
    }

    var normalMode: [UInt16: ClickActionConfig] = [:]
    var gridMode: [UInt16: ClickActionConfig] = [:]
    var hintMode: [UInt16: ClickActionConfig] = [:]

    /// Modifiers to hold during drag operation (e.g., Shift for constrained movement)
    /// These are applied to mouseDown/mouseDrag/mouseUp events
    var dragModeModifiers: UInt64 = 0
}

// MARK: - UserSettings

class UserSettings: ObservableObject, SettingsProviding {
    // MARK: - Lifecycle

    init() {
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
    @AppStorage("showDebugOverlay") var showDebugOverlay = true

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

    /// Smart Cache Invalidation (UIChangeWatcher)
    /// When disabled, hint cache relies on TTL-only (30s) — reduces CPU on notification-heavy apps
    @AppStorage("uiChangeWatcherEnabled") var uiChangeWatcherEnabled = true

    /// Animations
    @AppStorage("animationsEnabled") var animationsEnabled = true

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
        guard let code = keyMapping.first(where: { $0.value == action })?.key else {
            return "?"
        }
        return keyCodeToString(code)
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
            vimModeConfigData = encoded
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
    @AppStorage("vimModeConfigData") private var vimModeConfigData = Data()

    private func saveMapping() {
        if let encoded = try? JSONEncoder().encode(keyMapping) {
            keyMappingData = encoded
        }
    }

    private func loadMapping() {
        if let decoded = try? JSONDecoder().decode([UInt16: MouseAction].self, from: keyMappingData), !decoded.isEmpty {
            keyMapping = decoded
        } else {
            // Defaults (YUIO)
            keyMapping = [
                0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x1F: .moveRight, // Y U I O
                0x31: .click, 0x0C: .click, // Space, Q
                0x0E: .rightClick, // E
                0x0B: .scrollUp, 0x09: .scrollDown, // B, V
                0x00: .actionMode, // A
            ]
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
        if let decoded = try? JSONDecoder().decode(VIMModeConfig.self, from: vimModeConfigData) {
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
