//
//  ActivationModifiers.swift
//  mouseless
//
//  Which modifier keys open the command layer, and the two rules that decide when it is open.
//  See docs/decisions/0008-activation-model.md.
//

import CoreGraphics
import Foundation

// MARK: - ModifierSide

/// Which physical key of a modifier pair counts. macOS reports the side in the device-dependent flag bits
/// (`NX_DEVICE*KEYMASK`, IOKit/hidsystem/IOLLEvent.h).
nonisolated enum ModifierSide: String, Codable, CaseIterable, Identifiable {
    case either
    case left
    case right

    // MARK: - Internal

    var id: String {
        rawValue
    }
}

// MARK: - ActivationMatchPolicy

nonisolated enum ActivationMatchPolicy: String, Codable, CaseIterable, Identifiable {
    /// Only the configured modifiers may be held to enter (default): ⌘⌥I, ⇧⌥ characters and ⌃⌥ window shortcuts pass.
    case exact
    /// Expert option and pre-v2 behavior: any combination that contains the configured modifiers enters.
    case superset

    // MARK: - Internal

    var id: String {
        rawValue
    }
}

// MARK: - ModifierFlagMask

/// Raw `CGEventFlags` bits the activation rules look at. Caps Lock, Fn, numeric pad, help and non-coalesced bits
/// are deliberately absent: arrow keys carry Fn + numeric pad, and Caps Lock must never change routing.
nonisolated enum ModifierFlagMask {
    /// ⇧ ⌃ ⌥ ⌘ (device-independent).
    static let generic: UInt64 = 0x1E_00_00
    /// Modifiers that may be added *after* entering without leaving the command layer (reserved for a precision
    /// modifier, Paket 05). ⌘ and ⌃ added later end the layer, so app and system shortcuts take over.
    static let toleratedInLayer: UInt64 = ModifierKey.shift.flag.rawValue
}

nonisolated extension ModifierKey {
    /// Cached `allCases`; the routing path must not allocate.
    static let all: [ModifierKey] = allCases

    /// `NX_DEVICEL*KEYMASK`.
    var leftDeviceMask: UInt64 {
        switch self {
        case .control: 0x00_00_00_01
        case .shift: 0x00_00_00_02
        case .command: 0x00_00_00_08
        case .option: 0x00_00_00_20
        }
    }

    /// `NX_DEVICER*KEYMASK`.
    var rightDeviceMask: UInt64 {
        switch self {
        case .shift: 0x00_00_00_04
        case .command: 0x00_00_00_10
        case .option: 0x00_00_00_40
        case .control: 0x00_00_20_00
        }
    }
}

// MARK: - ActivationModifierSet

/// 1–3 modifier keys plus the side that counts. Persisted as the generic mask (`activationModifierFlags`) and the
/// side (`activationModifierSide`) — see `SettingsMigration` v2.
nonisolated struct ActivationModifierSet: Codable, Equatable {
    // MARK: - Lifecycle

    init(rawValue: UInt64, side: ModifierSide = .either) {
        self.rawValue = rawValue & Self.allowedMask
        self.side = side
    }

    init(keys: [ModifierKey], side: ModifierSide = .either) {
        let limitedKeys = Array(keys.prefix(Self.maximumKeyCount))
        rawValue = limitedKeys.reduce(0) { partialResult, key in
            partialResult | key.flag.rawValue
        }
        self.side = side
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            rawValue: container.decode(UInt64.self, forKey: .rawValue),
            side: container.decodeIfPresent(ModifierSide.self, forKey: .side) ?? .either
        )
    }

    // MARK: - Internal

    static let maximumKeyCount = 3
    static let allowedMask = ModifierFlagMask.generic

    /// Right ⌥: never needed for typing when the left ⌥ types characters, thumb-reachable, no window-manager
    /// collisions. ADR 0008.
    static let `default` = ActivationModifierSet(keys: [.option], side: .right)

    /// Pre-v2 code default (either ⌥). Settings migration v2 moves it to `.default`.
    static let legacyDefault = ActivationModifierSet(keys: [.option])

    let rawValue: UInt64
    let side: ModifierSide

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
        let names = keys.map(\.name).joined(separator: " + ")
        switch side {
        case .either:
            return names
        case .left:
            return String(localized: "Left \(names)")
        case .right:
            return String(localized: "Right \(names)")
        }
    }

    var sanitized: ActivationModifierSet {
        let trimmed = Array(keys.prefix(Self.maximumKeyCount))
        if trimmed.isEmpty {
            return .default
        }
        return ActivationModifierSet(keys: trimmed, side: side)
    }

    /// What a shortcut recorder captured from raw modifier flags (NSEvent or CGEvent, device bits included).
    /// A single key keeps the side it was pressed on; combinations record "either side" — nobody means
    /// "only the left ⌃ and the left ⌥".
    static func recorded(fromRawFlags raw: UInt64) -> ActivationModifierSet {
        let generic = ActivationModifierSet(rawValue: raw)
        guard generic.count == 1, let key = generic.keys.first else {
            return generic
        }
        let left = raw & key.leftDeviceMask != 0
        let right = raw & key.rightDeviceMask != 0
        if left != right {
            return generic.withSide(right ? .right : .left)
        }
        return generic
    }

    func withSide(_ side: ModifierSide) -> ActivationModifierSet {
        ActivationModifierSet(rawValue: rawValue, side: side)
    }

    /// Entry rule: may a key event with these flags open the command layer?
    func allowsEntry(_ flags: CGEventFlags, policy: ActivationMatchPolicy) -> Bool {
        let raw = flags.rawValue
        guard holdsAllKeys(raw) else {
            return false
        }
        switch policy {
        case .superset:
            return true
        case .exact:
            return raw & ModifierFlagMask.generic == rawValue
        }
    }

    /// In-layer rule: does an already open command layer stay open? Adds tolerance for ⇧ (precision, Paket 05);
    /// ⌘, ⌃, a foreign ⌥ or the other side of a configured key close it (`holdsAllKeys` rejects the other side).
    func allowsStaying(_ flags: CGEventFlags, policy: ActivationMatchPolicy) -> Bool {
        let raw = flags.rawValue
        guard holdsAllKeys(raw) else {
            return false
        }
        switch policy {
        case .superset:
            return true
        case .exact:
            let extra = raw & ModifierFlagMask.generic & ~rawValue
            return extra & ~ModifierFlagMask.toleratedInLayer == 0
        }
    }

    /// True when every held ⇧⌃⌥⌘ belongs to this set on the configured side — e.g. the moment between releasing
    /// ⌃ and ⌥ of a ⌃⌥ tap. False for no modifiers at all.
    func heldModifiersAreSubset(_ flags: CGEventFlags) -> Bool {
        let raw = flags.rawValue
        let held = raw & ModifierFlagMask.generic
        guard held != 0, held & ~rawValue == 0 else {
            return false
        }
        for key in ModifierKey.all where raw & key.flag.rawValue != 0 {
            if !isOnConfiguredSide(key, raw) {
                return false
            }
        }
        return true
    }

    // MARK: - Private

    private enum CodingKeys: String, CodingKey {
        case rawValue
        case side
    }

    private func holdsAllKeys(_ raw: UInt64) -> Bool {
        guard !isEmpty else {
            return false
        }
        for key in ModifierKey.all where rawValue & key.flag.rawValue != 0 {
            if raw & key.flag.rawValue == 0 || !isOnConfiguredSide(key, raw) {
                return false
            }
        }
        return true
    }

    /// Side check for a held key. Events without any device bit (synthesized by other tools) never satisfy a
    /// left/right requirement: fail closed rather than guess.
    private func isOnConfiguredSide(_ key: ModifierKey, _ raw: UInt64) -> Bool {
        switch side {
        case .either:
            true
        case .left:
            raw & key.leftDeviceMask != 0 && raw & key.rightDeviceMask == 0
        case .right:
            raw & key.rightDeviceMask != 0 && raw & key.leftDeviceMask == 0
        }
    }
}
