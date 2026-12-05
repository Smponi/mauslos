//
//  KeyMapEditor.swift
//  mouseless
//
//  Pure edits of the key → action mapping. Several keys per action; one action per key.
//

import Foundation

enum KeyMapEditor {
    typealias Mapping = [UInt16: MouseAction]

    /// Bound keys of `action`, lowest key code first (stable display order).
    static func keys(for action: MouseAction, in mapping: Mapping) -> [UInt16] {
        mapping.compactMap { $0.value == action ? $0.key : nil }.sorted()
    }

    /// The *other* action that owns `keyCode` — the conflict to confirm before `assigning`.
    static func conflict(assigning keyCode: UInt16, to action: MouseAction, in mapping: Mapping) -> MouseAction? {
        guard let owner = mapping[keyCode], owner != action else {
            return nil
        }
        return owner
    }

    /// Adds `keyCode` to `action`. Keeps the action's other keys; takes the key from its previous owner
    /// (callers confirm that first via `conflict`).
    static func assigning(_ keyCode: UInt16, to action: MouseAction, in mapping: Mapping) -> Mapping {
        var result = mapping
        result[keyCode] = action
        return result
    }

    static func removing(_ keyCode: UInt16, from mapping: Mapping) -> Mapping {
        var result = mapping
        result.removeValue(forKey: keyCode)
        return result
    }

    static func defaultKeys(for action: MouseAction, defaults: Mapping) -> [UInt16] {
        keys(for: action, in: defaults)
    }

    static func isDefault(_ action: MouseAction, in mapping: Mapping, defaults: Mapping) -> Bool {
        keys(for: action, in: mapping) == defaultKeys(for: action, defaults: defaults)
    }

    /// Keys a per-action reset would take from other actions (key → current owner).
    static func resetConflicts(for action: MouseAction, in mapping: Mapping, defaults: Mapping) -> Mapping {
        var conflicts: Mapping = [:]
        for keyCode in defaultKeys(for: action, defaults: defaults) {
            if let owner = conflict(assigning: keyCode, to: action, in: mapping) {
                conflicts[keyCode] = owner
            }
        }
        return conflicts
    }

    /// Restores exactly the default keys of `action`; its custom keys are removed, default keys are taken back.
    static func resetting(_ action: MouseAction, in mapping: Mapping, defaults: Mapping) -> Mapping {
        var result = mapping.filter { $0.value != action }
        for keyCode in defaultKeys(for: action, defaults: defaults) {
            result[keyCode] = action
        }
        return result
    }
}
