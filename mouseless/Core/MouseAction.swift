//
//  MouseAction.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import CoreGraphics
import Foundation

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
