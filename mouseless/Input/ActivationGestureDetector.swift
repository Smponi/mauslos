//
//  ActivationGestureDetector.swift
//  mouseless
//
//  Tap-vs-hold recognition for the activation modifiers, plus the key-press bookkeeping the router needs.
//

import CoreGraphics
import Foundation

// MARK: - ActivationGestureDetector

/// Recognizes a *tap* of the activation modifiers: pressed exactly, nothing else in between, all released within
/// `tapThreshold`. Holding is the command layer and needs no recognition. Pure value type: the router classifies
/// each event and passes a timestamp from an injected clock. No timers, no I/O.
nonisolated struct ActivationGestureDetector: Equatable {
    enum Input: Equatable {
        /// Flags now satisfy the exact entry rule.
        case engaged
        /// Some configured keys are still down and nothing foreign is (between releasing ⌃ and ⌥ of ⌃⌥).
        case releasing
        /// No ⇧⌃⌥⌘ is held any more.
        case released
        /// Any other key down, mouse input, a foreign modifier, tap re-enable: no tap this time.
        case interrupted
    }

    static let defaultTapThreshold: TimeInterval = 0.22
    static let tapThresholdRange: ClosedRange<TimeInterval> = 0.12...0.5

    var tapThreshold: TimeInterval = defaultTapThreshold

    private(set) var armedAt: TimeInterval?

    /// Tap detection always uses the exact rule, also under the superset policy: a tap means "only these keys".
    static func classify(_ flags: CGEventFlags, activation: ActivationModifierSet) -> Input {
        if activation.allowsEntry(flags, policy: .exact) {
            return .engaged
        }
        if flags.rawValue & ModifierFlagMask.generic == 0 {
            return .released
        }
        return activation.heldModifiersAreSubset(flags) ? .releasing : .interrupted
    }

    /// Feeds one classified event. Returns true exactly when it completes a tap.
    mutating func handle(_ input: Input, at time: TimeInterval) -> Bool {
        switch input {
        case .engaged:
            if armedAt == nil {
                armedAt = time
            }
            return false
        case .releasing:
            return false
        case .released:
            guard let start = armedAt else {
                return false
            }
            armedAt = nil
            let elapsed = time - start
            return elapsed >= 0 && elapsed <= tapThreshold
        case .interrupted:
            armedAt = nil
            return false
        }
    }

    mutating func reset() {
        armedAt = nil
    }
}

// MARK: - KeyCodeSet

/// Allocation-free set of virtual key codes 0–255 (larger codes are ignored). Used on the event-tap path to pair
/// every consumed key-down with its key-up.
nonisolated struct KeyCodeSet: Equatable {
    // MARK: - Lifecycle

    init() {}

    init(_ keyCodes: some Sequence<UInt16>) {
        for keyCode in keyCodes {
            insert(keyCode)
        }
    }

    // MARK: - Internal

    var isEmpty: Bool {
        words == (0, 0, 0, 0)
    }

    static func == (lhs: KeyCodeSet, rhs: KeyCodeSet) -> Bool {
        lhs.words == rhs.words
    }

    func contains(_ keyCode: UInt16) -> Bool {
        guard let (index, bit) = Self.position(of: keyCode) else {
            return false
        }
        return word(at: index) & bit != 0
    }

    mutating func insert(_ keyCode: UInt16) {
        guard let (index, bit) = Self.position(of: keyCode) else {
            return
        }
        setWord(word(at: index) | bit, at: index)
    }

    @discardableResult
    mutating func remove(_ keyCode: UInt16) -> Bool {
        guard let (index, bit) = Self.position(of: keyCode), word(at: index) & bit != 0 else {
            return false
        }
        setWord(word(at: index) & ~bit, at: index)
        return true
    }

    mutating func removeAll() {
        words = (0, 0, 0, 0)
    }

    // MARK: - Private

    private var words: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)

    private static func position(of keyCode: UInt16) -> (Int, UInt64)? {
        guard keyCode < 256 else {
            return nil
        }
        return (Int(keyCode >> 6), UInt64(1) << UInt64(keyCode & 63))
    }

    private func word(at index: Int) -> UInt64 {
        switch index {
        case 0: words.0
        case 1: words.1
        case 2: words.2
        default: words.3
        }
    }

    private mutating func setWord(_ value: UInt64, at index: Int) {
        switch index {
        case 0: words.0 = value
        case 1: words.1 = value
        case 2: words.2 = value
        default: words.3 = value
        }
    }
}
