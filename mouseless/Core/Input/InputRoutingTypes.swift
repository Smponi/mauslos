//
//  InputRoutingTypes.swift
//  mouseless
//
//  Values the input router reads and produces. Everything here is nonisolated and Sendable: the router runs on
//  the event-tap thread and talks to the MainActor only through these values (ADR 0011).
//

import CoreGraphics
import Foundation

// MARK: - InputMode

/// Mouseless's input mode. The router's copy decides consume/pass; `EventTapManager.mode` follows it on main.
nonisolated enum InputMode: Equatable, Sendable {
    case inactive
    /// Activation modifiers held: bound keys act.
    case command
    case hint
    case grid
    /// Spotlight-style panel; it owns keyboard focus, so keys pass.
    case action
    case scroll

    // MARK: - Internal

    var isSpecial: Bool {
        switch self {
        case .hint,
             .grid,
             .action,
             .scroll: true
        case .inactive,
             .command: false
        }
    }
}

// MARK: - KeyInput

/// One keyboard event, copied out of the `CGEvent` before routing (the router never sees the event).
nonisolated struct KeyInput: Equatable, Sendable {
    // MARK: - Lifecycle

    init(
        kind: Kind,
        keyCode: UInt16,
        flags: CGEventFlags,
        isAutorepeat: Bool = false,
        character: Character? = nil,
        timestamp: UInt64 = 0
    ) {
        self.kind = kind
        self.keyCode = keyCode
        self.flags = flags
        self.isAutorepeat = isAutorepeat
        self.character = character
        self.timestamp = timestamp
    }

    /// Reads only `CGEvent` fields (thread-safe, no AppKit). Nil for non-keyboard types.
    init?(type: CGEventType, event: CGEvent) {
        let kind: Kind
        switch type {
        case .keyDown: kind = .keyDown
        case .keyUp: kind = .keyUp
        case .flagsChanged: kind = .flagsChanged
        default: return nil
        }
        self.init(
            kind: kind,
            keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags,
            isAutorepeat: kind == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            character: kind == .keyDown ? Self.firstCharacter(of: event) : nil,
            timestamp: event.timestamp
        )
    }

    // MARK: - Internal

    enum Kind: Equatable, Sendable {
        case keyDown
        case keyUp
        case flagsChanged
    }

    var kind: Kind
    var keyCode: UInt16
    var flags: CGEventFlags
    var isAutorepeat: Bool
    /// Lowercased first character the key types (layout-aware, from the event); key-down only. Hint and Scroll
    /// Mode match it against the hint alphabet. Never logged (Invariant 9).
    var character: Character?
    /// `CGEvent.timestamp`: compared with mouse timestamps for ordering only, so its unit does not matter.
    var timestamp: UInt64

    var isKey: Bool {
        kind != .flagsChanged
    }

    // MARK: - Private

    /// The event's own Unicode string (what `NSEvent.characters` reports), read into a stack buffer.
    private static func firstCharacter(of event: CGEvent) -> Character? {
        withUnsafeTemporaryAllocation(of: UniChar.self, capacity: 4) { buffer -> Character? in
            guard let base = buffer.baseAddress else {
                return nil
            }
            var length = 0
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: base)
            guard length > 0 else {
                return nil
            }
            return String(utf16CodeUnits: base, count: min(length, 4)).lowercased().first
        }
    }
}

// MARK: - MouseInput

/// A mouse button, drag or scroll event seen by the listen-only tap.
nonisolated struct MouseInput: Equatable, Sendable {
    // MARK: - Lifecycle

    init(kind: Kind = .button, isSynthetic: Bool, timestamp: UInt64 = 0) {
        self.kind = kind
        self.isSynthetic = isSynthetic
        self.timestamp = timestamp
    }

    init(type: CGEventType, event: CGEvent) {
        let kind: Kind =
            switch type {
            case .scrollWheel: .scroll
            case .leftMouseDragged: .drag
            default: .button
            }
        self.init(kind: kind, isSynthetic: MouselessEventMarker.isMarked(event), timestamp: event.timestamp)
    }

    // MARK: - Internal

    enum Kind: Equatable, Sendable {
        case button
        case drag
        case scroll
    }

    var kind: Kind
    /// Posted by Mouseless itself (`MouselessEventMarker`): output, not user input.
    var isSynthetic: Bool
    var timestamp: UInt64

    /// Revokes hint preparation. User input always; own output only when it scrolls content — own clicks and
    /// drag frames end in a mode exit (which resumes preparation) or AX notifications, and an own mouse-down
    /// must not cancel the Hint-drag that posted it.
    var changesTargets: Bool {
        !isSynthetic || kind == .scroll
    }
}

// MARK: - TapDisableReason

nonisolated enum TapDisableReason: Equatable, Sendable {
    /// The callback took too long (macOS's watchdog).
    case timeout
    /// macOS disabled the tap because of user input (for example around Secure Event Input).
    case userInput
}

// MARK: - RoutingDecision

nonisolated enum RoutingDecision: Equatable, Sendable {
    case consume
    case passThrough
}

// MARK: - ModeEntry

/// How the router entered a special mode; main runs the matching `enter…Mode`.
nonisolated enum ModeEntry: Equatable, Sendable {
    case hint(drag: Bool)
    case grid(drag: Bool)
    case action
    case scroll
    /// Activation tap → hints.
    case activationTap

    // MARK: - Internal

    var mode: InputMode {
        switch self {
        case .hint,
             .activationTap: .hint
        case .grid: .grid
        case .action: .action
        case .scroll: .scroll
        }
    }
}

// MARK: - ModeExit

/// Why the router left a mode; main maps it onto the matching `exit…Mode` / cleanup reason.
nonisolated enum ModeExit: Equatable, Sendable {
    /// Esc, or the activation tap that hides hints.
    case cancellation
    /// Scroll Mode's Space/Enter (and Esc) finish normally.
    case completion
    /// Activation modifiers released or a foreign modifier added: the command layer closes.
    case layerReleased
    /// A mouse event that belonged inside the activation tap arrived after the tap completed.
    case lateMouseInput
}

// MARK: - InputEffect

/// Work for the MainActor, produced by one routing decision. Applied FIFO by `EventTapManager.apply(_:)`.
nonisolated enum InputEffect: Equatable, Sendable {
    case entered(ModeEntry)
    case exited(InputMode, ModeExit)
    case enteredCommandLayer
    /// A bound key went down in the command layer (logging, clicks, motion, drag toggle; mode entries arrive
    /// as a separate `.entered`).
    case commandAction(MouseAction, keyCode: UInt16)
    /// Key-up of a consumed key-down: stop that key's motion.
    case motionKeyReleased(keyCode: UInt16)
    case precisionChanged(Bool)
    /// A key the active special mode consumed; main hands it to the mode's controller.
    case modeKey(InputMode, KeyInput)
    /// The tap was disabled by macOS and is enabled again.
    case tapReenabled(TapDisableReason)
    /// First user input after a quiet period — a mouse event that changes targets or a key-down that passed to an
    /// app: revoke hint preparation (coalesced per burst, see `PreparationActivity`).
    case invalidatePreparation
    /// Space inside an armed click echo: click again at the same spot, one click state higher.
    case clickEcho
    /// The echo ended early (another key, user mouse input, tap trouble); its ring goes away.
    case clickEchoEnded
}

// MARK: - ClickEchoWindow

/// After a Grid click, Space within the system double-click interval is the next click of the same multi-click,
/// exactly as a second mouse press would be. Deadlines are on the router's clock (`CACurrentMediaTime`).
nonisolated struct ClickEchoWindow: Equatable, Sendable {
    var deadline: CFTimeInterval
    let interval: CFTimeInterval
    /// Follow-up clicks still allowed (a triple click is the last).
    var remaining: Int
}

// MARK: - StampedEffect

/// An effect plus the router's mode generation when it was produced. Main applies mode-bound effects only while
/// it is still in that generation, so keys decided for a mode main has already left are dropped, not misrouted.
nonisolated struct StampedEffect: Equatable, Sendable {
    let effect: InputEffect
    let generation: UInt64
}

// MARK: - RoutingSnapshot

/// The settings the router needs, copied on main (start, settings change) and handed to the router in one store.
/// The router never reads `UserSettings` (Invariant 14).
nonisolated struct RoutingSnapshot: Equatable, Sendable {
    var activation = ActivationModifierSet.default
    var matchPolicy = ActivationMatchPolicy.exact
    var tapThreshold = ActivationGestureDetector.defaultTapThreshold
    var tapToShowHints = true
    var hintModeEnabled = true
    var gridModeEnabled = true
    var actionModeEnabled = true
    var scrollModeEnabled = true
    var keyMapping: [UInt16: MouseAction] = [:]
    /// Keys with a command-layer click config: the click wins over the bound action (no mode entry).
    var clickConfigKeys = KeyCodeSet()
}
