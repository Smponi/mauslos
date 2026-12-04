//
//  InputRouter.swift
//  mouseless
//
//  The consume/pass decision for every keyboard event, as a pure value state machine (ADR 0011).
//

import CoreFoundation
import CoreGraphics

// MARK: - InputRouter

/// Decides synchronously, from its own state and a `RoutingSnapshot`, whether an event is consumed. Every decision
/// that changes what the *next* event means (entering Hint Mode, closing the command layer, pairing a key-up)
/// changes this state at once; everything the MainActor must do (overlays, controllers, motion) is appended to
/// `outbox` as an effect. No I/O, no locks, no AppKit, no allocation on the hot path beyond the outbox's capacity.
///
/// Pipeline (first stage that decides wins): running → paired key-up/auto-repeat → activation tap → [VIM, main
/// hosting only] → special mode → command layer → pass.
nonisolated struct InputRouter {
    // MARK: - Lifecycle

    init() {
        outbox.reserveCapacity(16)
    }

    // MARK: - Internal

    var snapshot = RoutingSnapshot()
    /// Key-downs the command layer consumed; their key-ups and auto-repeats are consumed too (Invariant 11).
    var consumedKeyDowns = KeyCodeSet()
    var gesture = ActivationGestureDetector()
    /// Effects of the decisions so far, drained into the effect queue by `InputRoutingCore` after each call.
    var outbox: [StampedEffect] = []

    private(set) var isRunning = false
    private(set) var mode = InputMode.inactive
    /// Bumped on every mode change (router- or main-initiated); stamps effects. See `StampedEffect`.
    private(set) var generation: UInt64 = 0
    private(set) var isPrecisionHeld = false
    /// `KeyInput.timestamp` of the event that entered the current special mode (0 = unknown: synthesized, or main
    /// adopted the mode). Only meaningful while `mode.isSpecial`.
    private(set) var modeEntryTimestamp: UInt64 = 0
    /// Armed by main after a Grid click; see `ClickEchoWindow`.
    private(set) var clickEcho: ClickEchoWindow?

    @discardableResult
    mutating func start() -> UInt64 {
        reset()
        isRunning = true
        return generation
    }

    mutating func stop() {
        reset()
        isRunning = false
    }

    // MARK: Keyboard

    /// The whole pipeline without VIM (tap-thread hosting).
    mutating func route(_ input: KeyInput, now: CFTimeInterval, isSecureInput: () -> Bool) -> RoutingDecision {
        routePrefix(input, now: now, isSecureInput: isSecureInput) ?? routeSuffix(input)
    }

    /// Stages before VIM. Nil = continue (VIM, then `routeSuffix`).
    mutating func routePrefix(
        _ input: KeyInput,
        now: CFTimeInterval,
        isSecureInput: () -> Bool
    )
        -> RoutingDecision? {
        guard isRunning else {
            return .passThrough
        }
        // Any keyboard event after a completed tap proves its mouse window is closed (see `noteMouse`).
        lastTap = nil
        updatePrecision(input)
        if let decision = routeConsumedKeyCompletion(input) {
            return decision
        }
        if let decision = routeClickEcho(input, now: now) {
            return decision
        }
        return routeActivationGesture(input, now: now, isSecureInput: isSecureInput)
    }

    /// Stages after VIM: special mode, command layer, pass.
    mutating func routeSuffix(_ input: KeyInput) -> RoutingDecision {
        guard isRunning else {
            return .passThrough
        }
        if let decision = routeSpecialMode(input) {
            return decision
        }
        updateCommandLayer(flags: input.flags)
        return routeCommandLayer(input) ?? .passThrough
    }

    // MARK: Mouse

    /// User mouse input cancels an armed activation tap. Ordering between the keyboard tap and the listen-only
    /// mouse tap comes from one serial thread; event timestamps make it exact: a click *before* the press does
    /// not cancel, and a click inside the press–release window that is delivered after the release still
    /// revokes the hints that tap opened.
    mutating func noteMouse(_ input: MouseInput) {
        guard isRunning, !input.isSynthetic else {
            return
        }
        if clickEcho != nil {
            endClickEcho()
        }
        if gesture.armedAt != nil {
            if Self.isOrdered(armedTimestamp, before: input.timestamp) {
                gesture.reset()
            }
            return
        }
        guard let tap = lastTap, input.timestamp != 0, tap.armed != 0 else {
            return
        }
        if input.timestamp > tap.released {
            lastTap = nil
        } else if input.timestamp >= tap.armed {
            lastTap = nil
            if mode == .hint, generation == tap.generation {
                leaveMode(.lateMouseInput)
            }
        }
    }

    /// A user mouse event older than the event that entered the current special mode happened before the
    /// interaction (the mouse tap can deliver late): it must not revoke it. Unknown timestamps never predate.
    func predatesModeEntry(_ input: MouseInput) -> Bool {
        mode.isSpecial && modeEntryTimestamp != 0 && input.timestamp != 0 && input.timestamp < modeEntryTimestamp
    }

    // MARK: Tap health

    /// macOS disabled the tap and it is enabled again. A timeout may have let events pass unseen, so any active
    /// interaction ends (main releases drags); user-input disables only reset the gesture.
    mutating func tapWasDisabled(_ reason: TapDisableReason) {
        gesture.reset()
        lastTap = nil
        guard isRunning else {
            return
        }
        if clickEcho != nil {
            endClickEcho()
        }
        if reason == .timeout, mode != .inactive {
            mode = .inactive
            generation &+= 1
        }
        emit(.tapReenabled(reason))
    }

    // MARK: Main → router

    /// Main changed the mode on its own (target selected, zero hints, app switch, display change, VIM). Accepted
    /// only if the router has not moved on since the generation main last applied; otherwise the router's newer
    /// decisions are still queued for main and win. Returns the generation main is now in.
    mutating func adopt(_ newMode: InputMode, basedOn expected: UInt64) -> UInt64? {
        guard isRunning, expected == generation else {
            return nil
        }
        if newMode != mode {
            mode = newMode
            generation &+= 1
            modeEntryTimestamp = 0
        }
        return generation
    }

    /// Main clicked (Grid commit) and offers follow-up clicks until `now + interval`; each one restarts the window,
    /// like the gap between presses of a real double click.
    mutating func armClickEcho(interval: CFTimeInterval, remaining: Int, now: CFTimeInterval) {
        guard isRunning, remaining > 0, interval > 0 else {
            return
        }
        clickEcho = ClickEchoWindow(deadline: now + interval, interval: interval, remaining: remaining)
    }

    // MARK: - Private

    private struct CompletedTap {
        let armed: UInt64
        let released: UInt64
        let generation: UInt64
    }

    /// Space.
    private static let echoKey: UInt16 = 0x31

    /// `KeyInput.timestamp` of the flagsChanged that armed the gesture.
    private var armedTimestamp: UInt64 = 0
    private var lastTap: CompletedTap?

    /// Zero timestamps (synthesized events) carry no order: treat them as "now".
    private static func isOrdered(_ earlier: UInt64, before later: UInt64) -> Bool {
        earlier == 0 || later == 0 || later >= earlier
    }

    private mutating func reset() {
        mode = .inactive
        generation &+= 1
        consumedKeyDowns.removeAll()
        gesture.reset()
        lastTap = nil
        armedTimestamp = 0
        isPrecisionHeld = false
        clickEcho = nil
        outbox.removeAll(keepingCapacity: true)
    }

    /// Space inside the echo window is the next click; its key-up is paired (Invariant 11). Any other key-down ends
    /// the echo and routes normally, so typing right after a click is never swallowed. Modifier changes (letting go
    /// of the layer) and key-ups keep it.
    private mutating func routeClickEcho(_ input: KeyInput, now: CFTimeInterval) -> RoutingDecision? {
        guard let echo = clickEcho, input.kind == .keyDown else {
            return nil
        }
        let isEchoKey = input.keyCode == Self.echoKey && !input.isAutorepeat
        guard isEchoKey, now <= echo.deadline, mode == .inactive || mode == .command else {
            endClickEcho()
            return nil
        }
        consumedKeyDowns.insert(input.keyCode)
        clickEcho = echo.remaining > 1
            ? ClickEchoWindow(deadline: now + echo.interval, interval: echo.interval, remaining: echo.remaining - 1)
            : nil
        emit(.clickEcho)
        return .consume
    }

    private mutating func endClickEcho() {
        clickEcho = nil
        emit(.clickEchoEnded)
    }

    /// ⇧ while moving = precision speed (ADR 0009); tracked from every key/flags event.
    private mutating func updatePrecision(_ input: KeyInput) {
        guard input.kind != .keyUp else {
            return
        }
        let held = input.flags.contains(.maskShift)
        guard held != isPrecisionHeld else {
            return
        }
        isPrecisionHeld = held
        emit(.precisionChanged(held))
    }

    /// Key-up of a consumed key-down: always consumed (stops its motion). Auto-repeat: consumed once the layer is
    /// gone. A fresh key-down means its key-up was lost (tap disabled): forget it and route normally.
    private mutating func routeConsumedKeyCompletion(_ input: KeyInput) -> RoutingDecision? {
        guard input.isKey, consumedKeyDowns.contains(input.keyCode) else {
            return nil
        }
        if input.kind == .keyUp {
            consumedKeyDowns.remove(input.keyCode)
            emit(.motionKeyReleased(keyCode: input.keyCode))
            return .consume
        }
        guard input.isAutorepeat else {
            consumedKeyDowns.remove(input.keyCode)
            return nil
        }
        return mode == .command ? nil : .consume
    }

    private mutating func routeActivationGesture(
        _ input: KeyInput,
        now: CFTimeInterval,
        isSecureInput: () -> Bool
    )
        -> RoutingDecision? {
        switch input.kind {
        case .flagsChanged:
            let range = ActivationGestureDetector.tapThresholdRange
            gesture.tapThreshold = min(max(snapshot.tapThreshold, range.lowerBound), range.upperBound)
            let classified = ActivationGestureDetector.classify(input.flags, activation: snapshot.activation)
            let wasArmed = gesture.armedAt != nil
            let armedTimestamp = armedTimestamp
            guard gesture.handle(classified, at: now) else {
                if !wasArmed, gesture.armedAt != nil {
                    self.armedTimestamp = input.timestamp
                }
                return nil
            }
            return completeActivationTap(armed: armedTimestamp, released: input.timestamp, isSecureInput)
        case .keyDown:
            gesture.reset()
            return nil
        case .keyUp:
            return nil
        }
    }

    private mutating func completeActivationTap(
        armed: UInt64,
        released: UInt64,
        _ isSecureInput: () -> Bool
    )
        -> RoutingDecision? {
        guard snapshot.tapToShowHints, snapshot.hintModeEnabled, !isSecureInput() else {
            return nil
        }
        switch mode {
        case .inactive,
             .command:
            enterMode(.activationTap, at: armed)
            lastTap = CompletedTap(armed: armed, released: released, generation: generation)
            // The release reaches apps like any modifier release; they saw the press.
            return .passThrough
        case .hint:
            leaveMode(.cancellation)
            // Hint Mode swallowed the press, so the release too.
            return .consume
        case .grid,
             .action,
             .scroll:
            return nil
        }
    }
}

// MARK: - Modes and command layer

nonisolated extension InputRouter {
    // MARK: - Internal

    mutating func enterMode(_ entry: ModeEntry, at timestamp: UInt64 = 0) {
        mode = entry.mode
        generation &+= 1
        modeEntryTimestamp = timestamp
        emit(.entered(entry))
    }

    mutating func leaveMode(_ reason: ModeExit) {
        let previous = mode
        mode = .inactive
        generation &+= 1
        emit(.exited(previous, reason))
    }

    mutating func emit(_ effect: InputEffect) {
        outbox.append(StampedEffect(effect: effect, generation: generation))
    }

    // MARK: - Private

    private static let escape: UInt16 = 0x35
    private static let space: UInt16 = 0x31
    private static let returnKey: UInt16 = 0x24

    /// Special modes own the keyboard: Hint, Grid and Scroll consume every key event, Action passes (its panel
    /// has focus). Exit keys switch the router at once, so typing right after Esc reaches the app.
    private mutating func routeSpecialMode(_ input: KeyInput) -> RoutingDecision? {
        switch mode {
        case .hint:
            if input.kind == .keyDown {
                if input.keyCode == Self.escape {
                    leaveMode(.cancellation)
                } else {
                    emit(.modeKey(.hint, input))
                }
            }
            return .consume
        case .grid:
            if input.kind == .keyDown, input.keyCode == Self.escape, !isMovementKey(Self.escape) {
                leaveMode(.cancellation)
            } else {
                emit(.modeKey(.grid, input))
            }
            return .consume
        case .scroll:
            routeScrollKey(input)
            return .consume
        case .action:
            return .passThrough
        case .inactive,
             .command:
            return nil
        }
    }

    private mutating func routeScrollKey(_ input: KeyInput) {
        let isExitKey = input.keyCode == Self.escape || input.keyCode == Self.space || input.keyCode == Self.returnKey
        switch input.kind {
        case .keyDown where isExitKey:
            leaveMode(.completion)
        case .keyDown,
             .keyUp:
            emit(.modeKey(.scroll, input))
        case .flagsChanged:
            break
        }
    }

    /// Opens the layer on the entry rule, keeps it on the in-layer rule (ADR 0008). Only for inactive/command.
    private mutating func updateCommandLayer(flags: CGEventFlags) {
        switch mode {
        case .inactive:
            if snapshot.activation.allowsEntry(flags, policy: snapshot.matchPolicy) {
                mode = .command
                generation &+= 1
                emit(.enteredCommandLayer)
            }
        case .command:
            if !snapshot.activation.allowsStaying(flags, policy: snapshot.matchPolicy) {
                leaveMode(.layerReleased)
            }
        case .hint,
             .grid,
             .action,
             .scroll:
            break
        }
    }

    /// Bound key-down in the layer: remember it (pairing), hand the action to main, enter its mode right here.
    /// Unbound keys and key-ups of presses the app saw pass.
    private mutating func routeCommandLayer(_ input: KeyInput) -> RoutingDecision? {
        guard mode == .command else {
            return nil
        }
        guard input.isKey else {
            return .passThrough
        }
        guard input.kind == .keyDown, let action = snapshot.keyMapping[input.keyCode] else {
            return nil
        }
        consumedKeyDowns.insert(input.keyCode)
        emit(.commandAction(action, keyCode: input.keyCode))
        if !snapshot.clickConfigKeys.contains(input.keyCode), let entry = modeEntry(for: action) {
            enterMode(entry, at: input.timestamp)
        }
        return .consume
    }

    private func modeEntry(for action: MouseAction) -> ModeEntry? {
        switch action {
        case .hintMode: snapshot.hintModeEnabled ? .hint(drag: false) : nil
        case .hintModeDrag: snapshot.hintModeEnabled ? .hint(drag: true) : nil
        case .gridMode: snapshot.gridModeEnabled ? .grid(drag: false) : nil
        case .gridModeDrag: snapshot.gridModeEnabled ? .grid(drag: true) : nil
        case .actionMode: snapshot.actionModeEnabled ? .action : nil
        case .scrollMode: snapshot.scrollModeEnabled ? .scroll : nil
        case .moveUp,
             .moveDown,
             .moveLeft,
             .moveRight,
             .scrollUp,
             .scrollDown,
             .scrollLeft,
             .scrollRight,
             .click,
             .rightClick,
             .doubleClick,
             .dragToggle: nil
        }
    }

    /// Grid moves the pointer with bound movement keys once a cell is chosen; such a key is never Grid's exit.
    private func isMovementKey(_ keyCode: UInt16) -> Bool {
        switch snapshot.keyMapping[keyCode] {
        case .moveUp,
             .moveDown,
             .moveLeft,
             .moveRight: true
        default: false
        }
    }
}
