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

    // Key Mapping Data
    @AppStorage("keyMapping") private var keyMappingData: Data = Data()
    
    @Published var keyMapping: [UInt16: MouseAction] = [:]
    // In UserSettings.swift ergänzen:
    @AppStorage("selectedModifier") var selectedModifierRaw: Int = ModifierKey.option.rawValue

    var selectedModifier: ModifierKey {
        ModifierKey(rawValue: selectedModifierRaw) ?? .option
    }
    init() {
        loadMapping()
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
                0x0B: .scrollUp, 0x09: .scrollDown // B, V
                // ... Rest der Defaults
            ]
            saveMapping()
        }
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
