//
//  MouseAction.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import SwiftUI
import Combine

// Alle verfügbaren Aktionen
enum MouseAction: String, CaseIterable, Codable, Identifiable {
    case moveUp, moveDown, moveLeft, moveRight
    case click, rightClick, doubleClick
    case scrollUp, scrollDown, scrollLeft, scrollRight
    case dragToggle
    case hintMode
    case gridMode
    case actionMode
    case hintModeDrag  // Start Hint Mode in drag mode (mouseDown at cursor)
    case gridModeDrag  // Start Grid Mode in drag mode (mouseDown at cursor)

    var id: String { rawValue }

    var label: String {
        switch self {
        case .moveUp: return "Move Up"
        case .moveDown: return "Move Down"
        case .moveLeft: return "Move Left"
        case .moveRight: return "Move Right"
        case .click: return "Left Click"
        case .rightClick: return "Right Click"
        case .doubleClick: return "Double Click"
        case .scrollUp: return "Scroll Up"
        case .scrollDown: return "Scroll Down"
        case .scrollLeft: return "Scroll Left"
        case .scrollRight: return "Scroll Right"
        case .dragToggle: return "Toggle Drag"
        case .hintMode: return "Hint Mode"
        case .gridMode: return "Grid Mode"
        case .actionMode: return "Action Mode"
        case .hintModeDrag: return "Hint Mode (Drag)"
        case .gridModeDrag: return "Grid Mode (Drag)"
        }
    }

    /// Movement vector for cursor movement actions, nil for non-movement actions
    var movementVector: CGVector? {
        switch self {
        case .moveUp: return CGVector(dx: 0, dy: -1)
        case .moveDown: return CGVector(dx: 0, dy: 1)
        case .moveLeft: return CGVector(dx: -1, dy: 0)
        case .moveRight: return CGVector(dx: 1, dy: 0)
        default: return nil
        }
    }
}

enum ModifierKey: Int, CaseIterable, Identifiable {
    case option = 524288    // maskAlternate
    case command = 1048576  // maskCommand
    case control = 262144   // maskControl
    case shift = 131072     // maskShift
    
    var id: Int { rawValue }
    
    var label: String {
        switch self {
        case .option: return "⌥ Option"
        case .command: return "⌘ Command"
        case .control: return "⌃ Control"
        case .shift: return "⇧ Shift"
        }
    }
    
    var flag: CGEventFlags {
        CGEventFlags(rawValue: UInt64(self.rawValue))
    }
}

// MARK: - Click Action Configuration

enum MouseButton: Int, Codable, CaseIterable, Identifiable {
    case left = 0
    case right = 1
    case middle = 2
    case button4 = 3
    case button5 = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .left: return "Left Click"
        case .right: return "Right Click"
        case .middle: return "Middle Click"
        case .button4: return "Button 4"
        case .button5: return "Button 5"
        }
    }

    var cgButton: CGMouseButton {
        switch self {
        case .left: return .left
        case .right: return .right
        case .middle: return .center
        case .button4, .button5: return .left
        }
    }

    var eventTypes: (down: CGEventType, up: CGEventType) {
        switch self {
        case .left: return (.leftMouseDown, .leftMouseUp)
        case .right: return (.rightMouseDown, .rightMouseUp)
        case .middle, .button4, .button5: return (.otherMouseDown, .otherMouseUp)
        }
    }
}

enum ClickType: Int, Codable, CaseIterable, Identifiable {
    case single = 1
    case double = 2
    case triple = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .single: return "Single"
        case .double: return "Double"
        case .triple: return "Triple"
        }
    }
}

struct ClickActionConfig: Codable, Equatable, Identifiable {
    let id: UUID
    let mouseButton: MouseButton
    let clickType: ClickType
    let intentionalModifiers: UInt64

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

    var modifierFlags: CGEventFlags {
        CGEventFlags(rawValue: intentionalModifiers)
    }

    var displayName: String {
        var parts: [String] = []

        let flags = CGEventFlags(rawValue: intentionalModifiers)
        if flags.contains(.maskCommand) { parts.append("⌘") }
        if flags.contains(.maskShift) { parts.append("⇧") }
        if flags.contains(.maskAlternate) { parts.append("⌥") }
        if flags.contains(.maskControl) { parts.append("⌃") }

        if clickType != .single {
            parts.append(clickType.label)
        }
        parts.append(mouseButton.label)

        return parts.joined(separator: " ")
    }
}

struct ModeClickConfig: Codable, Equatable {
    var normalMode: [UInt16: ClickActionConfig] = [:]
    var gridMode: [UInt16: ClickActionConfig] = [:]
    var hintMode: [UInt16: ClickActionConfig] = [:]

    // Modifiers to hold during drag operation (e.g., Shift for constrained movement)
    // These are applied to mouseDown/mouseDrag/mouseUp events
    var dragModeModifiers: UInt64 = 0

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
}

class UserSettings: ObservableObject, SettingsProviding {
    static let shared = UserSettings()
    
    // --- Einstellungen ---
    @AppStorage("activationModifier") var activationModifierRaw: Int = 581342 // Option
    @AppStorage("cursorSpeed") var cursorSpeed: Double = 20.0
    @AppStorage("hintCharacters") var hintCharacters: String = "asdfghjkl"
    
    // Hint Tiefe
    @AppStorage("hintScanningDepth") var hintScanningDepth: Int = 15

    // Grid Mode Settings
    @AppStorage("gridRightClickModifier") var gridRightClickModifierRaw: Int = ModifierKey.shift.rawValue

    var gridRightClickModifier: ModifierKey {
        ModifierKey(rawValue: gridRightClickModifierRaw) ?? .shift
    }

    // Logging Settings (opt-in)
    @AppStorage("loggingEnabled") var loggingEnabled: Bool = false
    @AppStorage("loggingLevel") var loggingLevel: Int = LogLevel.info.rawValue
    @AppStorage("showDebugOverlay") var showDebugOverlay: Bool = true

    // Key Mapping Data
    @AppStorage("keyMapping") private var keyMappingData: Data = Data()

    @Published var keyMapping: [UInt16: MouseAction] = [:]
    // In UserSettings.swift ergänzen:
    @AppStorage("selectedModifier") var selectedModifierRaw: Int = ModifierKey.option.rawValue

    var selectedModifier: ModifierKey {
        ModifierKey(rawValue: selectedModifierRaw) ?? .option
    }

    // Click Configuration
    @AppStorage("modeClickConfigData") private var modeClickConfigData: Data = Data()
    @Published var modeClickConfig: ModeClickConfig = .default

    // Scroll Settings
    @AppStorage("scrollSpeed") var scrollSpeed: Double = 5.0
    @AppStorage("scrollAcceleration") var scrollAcceleration: Bool = true
    @AppStorage("scrollAccelerationMax") var scrollAccelerationMax: Double = 3.0

    // VIM Mode Settings
    @AppStorage("vimModeConfigData") private var vimModeConfigData: Data = Data()
    @Published var vimModeConfig: VIMModeConfig = .default

    var vimModeEnabled: Bool {
        vimModeConfig.enabled
    }

    // Action Mode Settings
    @AppStorage("actionModeIncludeSystemMenu") var actionModeIncludeSystemMenu: Bool = false
    @AppStorage("actionModeShowHintLabels") var actionModeShowHintLabels: Bool = true

    // Mode Enable/Disable
    @AppStorage("hintModeEnabled") var hintModeEnabled: Bool = true
    @AppStorage("gridModeEnabled") var gridModeEnabled: Bool = true
    @AppStorage("actionModeEnabled") var actionModeEnabled: Bool = true

    init() {
        loadMapping()
        loadModeClickConfig()
        loadVIMModeConfig()
    }
    
    // Helpers
    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }
    
    func keyLabel(for action: MouseAction) -> String {
        guard let code = keyMapping.first(where: { $0.value == action })?.key else { return "?" }
        return keyCodeToString(code)
    }
    
    // --- Persistence Fix ---
    
    func updateKeybinding(action: MouseAction, keyCode: UInt16) {
        // 1. Altes Binding löschen (damit keine Konflikte entstehen)
        var newMapping = keyMapping.filter { $0.value != action }
        
        // 2. Neues setzen
        newMapping[keyCode] = action
        
        // 3. Zuweisen (löst UI Update aus)
        self.keyMapping = newMapping
        
        // 4. SPEICHERN!
        saveMapping()
        
        logInfo(.settings, "Keybinding: \(action.label) -> \(keyCode)")
    }
    
    private func saveMapping() {
        if let encoded = try? JSONEncoder().encode(keyMapping) {
            keyMappingData = encoded
        }
    }
    
    private func loadMapping() {
        if let decoded = try? JSONDecoder().decode([UInt16: MouseAction].self, from: keyMappingData), !decoded.isEmpty {
            self.keyMapping = decoded
        } else {
            // Defaults (YUIO)
            self.keyMapping = [
                0x10: .moveLeft, 0x20: .moveDown, 0x22: .moveUp, 0x1F: .moveRight, // Y U I O
                0x31: .click, 0x0C: .click,        // Space, Q
                0x0E: .rightClick,                 // E
                0x0B: .scrollUp, 0x09: .scrollDown, // B, V
                0x00: .actionMode                   // A
            ]
            saveMapping()
        }
    }

    // MARK: - Click Configuration Helpers

    func saveModeClickConfig() {
        if let encoded = try? JSONEncoder().encode(modeClickConfig) {
            modeClickConfigData = encoded
        }
    }

    private func loadModeClickConfig() {
        if let decoded = try? JSONDecoder().decode(ModeClickConfig.self, from: modeClickConfigData) {
            self.modeClickConfig = decoded
        } else {
            self.modeClickConfig = .default
            saveModeClickConfig()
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

    enum ClickConfigMode: String, CaseIterable, Identifiable {
        case normal = "Normal Mode"
        case grid = "Grid Mode"
        case hint = "Hint Mode"

        var id: String { rawValue }
    }

    // MARK: - Drag Mode Configuration

    func updateDragModeModifiers(_ modifiers: UInt64) {
        modeClickConfig.dragModeModifiers = modifiers
        saveModeClickConfig()
    }

    var dragModeModifierFlags: CGEventFlags {
        CGEventFlags(rawValue: modeClickConfig.dragModeModifiers)
    }

    // MARK: - VIM Mode Configuration

    func saveVIMModeConfig() {
        if let encoded = try? JSONEncoder().encode(vimModeConfig) {
            vimModeConfigData = encoded
        }
    }

    private func loadVIMModeConfig() {
        if let decoded = try? JSONDecoder().decode(VIMModeConfig.self, from: vimModeConfigData) {
            self.vimModeConfig = decoded
        } else {
            self.vimModeConfig = .default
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

    // Simple Mapping Helper
    private func keyCodeToString(_ code: UInt16) -> String {
        switch code {
        case 0x1D: return "0"
        case 0x12: return "1"
        case 0x13: return "2"
        case 0x14: return "3"
        case 0x15: return "4"
        case 0x17: return "5"
        case 0x16: return "6"
        case 0x1A: return "7"
        case 0x1C: return "8"
        case 0x19: return "9"
        case 0x00: return "A"
        case 0x0B: return "B"
        case 0x08: return "C"
        case 0x02: return "D"
        case 0x0E: return "E"
        case 0x03: return "F"
        case 0x05: return "G"
        case 0x04: return "H"
        case 0x22: return "I"
        case 0x26: return "J"
        case 0x28: return "K"
        case 0x25: return "L"
        case 0x2E: return "M"
        case 0x2D: return "N"
        case 0x1F: return "O"
        case 0x23: return "P"
        case 0x0C: return "Q"
        case 0x0F: return "R"
        case 0x01: return "S"
        case 0x11: return "T"
        case 0x20: return "U"
        case 0x09: return "V"
        case 0x0D: return "W"
        case 0x07: return "X"
        case 0x10: return "Y"
        case 0x06: return "Z"
        case 0x31: return "Space"
        case 0x24: return "Enter"
        case 0x33: return "Bksp"
        case 0x30: return "Tab"
        case 0x35: return "Esc"
        default: return String(format: "#%02X", code)
        }
    }
}
