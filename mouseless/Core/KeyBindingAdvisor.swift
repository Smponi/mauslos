//
//  KeyBindingAdvisor.swift
//  mouseless
//
//  Warns when activation + key is something the user may need elsewhere: a character or dead key of the active
//  layout, or a common macOS / app / window-manager shortcut.
//

import CoreGraphics
import Foundation

// MARK: - KeyBindingWarning

struct KeyBindingWarning: Equatable {
    enum Kind: Equatable {
        case typesCharacter(String)
        case deadKey
        case shortcut(KeyBindingAdvisor.ShortcutOwner)
    }

    /// e.g. "⌥ E"
    let combo: String
    let kind: Kind

    var message: String {
        switch kind {
        case let .typesCharacter(character):
            String(localized: "\(combo) types “\(character)” in your keyboard layout.")
        case .deadKey:
            String(localized: "\(combo) types an accent in your keyboard layout.")
        case let .shortcut(owner):
            String(localized: "\(combo) is \(owner.description).")
        }
    }
}

// MARK: - KeyBindingAdvisor

enum KeyBindingAdvisor {
    // MARK: - Internal

    enum ShortcutOwner: Equatable {
        case appStandard
        case macOS
        case developerToolsAndFinder
        case windowManagers
        case textEditing

        // MARK: - Internal

        var description: String {
            switch self {
            case .appStandard: String(localized: "a standard app shortcut")
            case .macOS: String(localized: "a macOS shortcut")
            case .developerToolsAndFinder: String(
                    localized: "a common ⌥⌘ shortcut (developer tools, Finder, Zoom, windows)"
                )
            case .windowManagers: String(localized: "a window shortcut in Rectangle and Magnet")
            case .textEditing: String(localized: "a text-editing shortcut")
            }
        }
    }

    /// One-sided activations (right ⌥) never warn: the other key of the pair keeps typing and shortcuts.
    static func warning(
        for keyCode: UInt16,
        activation: ActivationModifierSet,
        layout: KeyboardLayout?
    )
        -> KeyBindingWarning? {
        guard activation.side == .either, !activation.isEmpty else {
            return nil
        }
        let combo = "\(activation.displaySymbols) \(KeyCodeHelper.character(for: keyCode, in: layout))"
        if let owner = knownShortcutOwner(keyCode: keyCode, modifiers: activation.rawValue) {
            return KeyBindingWarning(combo: combo, kind: .shortcut(owner))
        }
        // ⌘ and ⌃ combinations do not insert text even where UCKeyTranslate reports a character.
        guard activation.rawValue & (command | control) == 0, let layout else {
            return nil
        }
        switch layout.translate(keyCode, modifiers: activation.keys) {
        case let .character(character):
            return KeyBindingWarning(combo: combo, kind: .typesCharacter(character))
        case .deadKey:
            return KeyBindingWarning(combo: combo, kind: .deadKey)
        case .nothing:
            return nil
        }
    }

    // MARK: - Private

    private static let command = ModifierKey.command.flag.rawValue
    private static let option = ModifierKey.option.flag.rawValue
    private static let control = ModifierKey.control.flag.rawValue

    private static let arrows: Set<UInt16> = [0x7B, 0x7C, 0x7D, 0x7E]

    /// Common defaults only — a hint, not a registry. Key codes are physical (US names in comments).
    private static let shortcutTable: [UInt64: (Set<UInt16>, ShortcutOwner)] = [
        // ⌘ Q W H M Tab Space C V X Z A S F N T O P ` ,
        command: (
            [
                0x0C,
                0x0D,
                0x04,
                0x2E,
                0x30,
                0x31,
                0x08,
                0x09,
                0x07,
                0x06,
                0x00,
                0x01,
                0x03,
                0x2D,
                0x11,
                0x1F,
                0x23,
                0x32,
                0x2B,
            ],
            .appStandard
        ),
        // ⌥⌘ I (DevTools) V (Finder move) Space (Finder search) D (Dock) Esc (Force Quit) 8 = - (Zoom) H M W
        command | option: (
            [0x22, 0x09, 0x31, 0x02, 0x35, 0x1C, 0x18, 0x1B, 0x04, 0x2E, 0x0D],
            .developerToolsAndFinder
        ),
        // ⌃⌘ Space (Character Viewer) F (Full Screen) Q (Lock Screen)
        command | control: ([0x31, 0x03, 0x0C], .macOS),
        // ⌃⌥ Return C D E F G T U I J K Delete = - plus arrows (Rectangle/Magnet defaults)
        control | option: (
            [
                0x24,
                0x08,
                0x02,
                0x0E,
                0x03,
                0x05,
                0x11,
                0x20,
                0x22,
                0x26,
                0x28,
                0x33,
                0x18,
                0x1B,
                0x7B,
                0x7C,
                0x7D,
                0x7E,
            ],
            .windowManagers
        ),
        // ⌃ A E K F B N P D H (Cocoa text editing)
        control: ([0x00, 0x0E, 0x28, 0x03, 0x0B, 0x2D, 0x23, 0x02, 0x04], .textEditing),
    ]

    private static func knownShortcutOwner(keyCode: UInt16, modifiers: UInt64) -> ShortcutOwner? {
        if modifiers == control, keyCode == 0x31 || arrows.contains(keyCode) {
            return .macOS // input source switch, Spaces, Mission Control
        }
        guard let (keys, owner) = shortcutTable[modifiers], keys.contains(keyCode) else {
            return nil
        }
        return owner
    }
}
