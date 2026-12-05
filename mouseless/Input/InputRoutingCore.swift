//
//  InputRoutingCore.swift
//  mouseless
//
//  The thread-safe boundary around `InputRouter`: one short lock per event, effects out through a FIFO queue.
//

import CoreFoundation
import Dispatch
import Synchronization

// MARK: - InputRoutingCore

/// Owns the router state behind a `Mutex`. The event-tap thread calls `route`/`noteMouse`; the MainActor calls
/// `update(_:)`, `adopt(_:basedOn:)`, `start()`/`stop()`. The lock is held only for the pure routing step and the
/// append to the effect queue — never across I/O, never while waiting for main (ADR 0011).
///
/// Why a `Mutex` and not an actor or a serial executor: the C callback must answer synchronously, and an actor
/// cannot be entered synchronously from a non-async context. The only contention is main's rare snapshot/mode
/// updates (settings change, mode exit), each a few hundred nanoseconds.
nonisolated final class InputRoutingCore: Sendable {
    // MARK: - Lifecycle

    init(
        effects: InputEffectQueue,
        preparationActivity: PreparationActivity = PreparationActivity(),
        clock: @escaping @Sendable () -> CFTimeInterval,
        isSecureInputEnabled: @escaping @Sendable () -> Bool
    ) {
        self.effects = effects
        self.preparationActivity = preparationActivity
        self.clock = clock
        self.isSecureInputEnabled = isSecureInputEnabled
    }

    // MARK: - Internal

    let effects: InputEffectQueue
    let preparationActivity: PreparationActivity

    // MARK: Event-tap thread (or main when VIM hosts the tap there)

    func route(_ input: KeyInput) -> RoutingDecision {
        let now = clock()
        return withRouter { router in
            let generation = router.generation
            let decision = router.route(input, now: now, isSecureInput: isSecureInputEnabled)
            notePassedKeyDown(input, decision, &router)
            endInputBurstOnModeEntry(since: generation, router)
            return decision
        }
    }

    /// Main-hosted path (VIM): a non-nil decision is final for the event, so a passed key-down counts here.
    func routePrefix(_ input: KeyInput) -> RoutingDecision? {
        let now = clock()
        return withRouter { router in
            let generation = router.generation
            let decision = router.routePrefix(input, now: now, isSecureInput: isSecureInputEnabled)
            if let decision {
                notePassedKeyDown(input, decision, &router)
            }
            endInputBurstOnModeEntry(since: generation, router)
            return decision
        }
    }

    /// Main-hosted path: runs only after VIM let the event through, so its decision is the final one.
    func routeSuffix(_ input: KeyInput) -> RoutingDecision {
        withRouter { router in
            let generation = router.generation
            let decision = router.routeSuffix(input)
            notePassedKeyDown(input, decision, &router)
            endInputBurstOnModeEntry(since: generation, router)
            return decision
        }
    }

    /// Gesture cancellation plus coalesced preparation revocation: only the first event of a burst queues
    /// `.invalidatePreparation`; 1,000 scroll events cost one main hop and one preparation (ADR 0011). Passed
    /// key-downs share the same burst (`notePassedKeyDown`). Events older than the current mode's entry never count.
    func noteMouse(_ input: MouseInput) {
        withRouter { router in
            router.noteMouse(input)
            if input.changesTargets, !router.predatesModeEntry(input), preparationActivity.record() {
                router.emit(.invalidatePreparation)
            }
        }
    }

    func tapWasDisabled(_ reason: TapDisableReason) {
        withRouter { $0.tapWasDisabled(reason) }
    }

    // MARK: MainActor

    @discardableResult
    func start() -> UInt64 {
        effects.discardAll()
        return withRouter { $0.start() }
    }

    func stop() {
        withRouter { $0.stop() }
        effects.discardAll()
    }

    func update(_ snapshot: RoutingSnapshot) {
        withRouter { router in
            if router.snapshot != snapshot {
                router.snapshot = snapshot
            }
        }
    }

    func adopt(_ mode: InputMode, basedOn generation: UInt64) -> UInt64? {
        withRouter { $0.adopt(mode, basedOn: generation) }
    }

    /// After a Grid click: Space within `interval` clicks again (see `ClickEchoWindow`).
    func armClickEcho(interval: CFTimeInterval, remaining: Int) {
        let now = clock()
        withRouter { $0.armClickEcho(interval: interval, remaining: remaining, now: now) }
    }

    /// Read-only view for diagnostics and tests.
    func read<Value>(_ body: (InputRouter) -> Value) -> Value {
        state.withLock { body($0) }
    }

    /// Test seam: edits router state directly (for example a lost key-up). Effects it emits are queued as usual.
    func modify(_ body: (inout InputRouter) -> Void) {
        withRouter(body)
    }

    // MARK: - Private

    private let state = Mutex(InputRouter())
    private let clock: @Sendable () -> CFTimeInterval
    private let isSecureInputEnabled: @Sendable () -> Bool

    /// A key-down that reaches an app (or Mouseless's own window) is user input that may change targets: it feeds
    /// the shared burst like mouse input, inside the decision's lock, so effect order is decision order. Consumed
    /// keys (Hint/Grid/Scroll, command layer, VIM), key-ups and flagsChanged never count — the system key monitor
    /// this replaces saw delivered key-downs only. Cost per passed key-down: one uncontended `Mutex`, one clock read.
    private func notePassedKeyDown(_ input: KeyInput, _ decision: RoutingDecision, _ router: inout InputRouter) {
        guard decision == .passThrough, input.kind == .keyDown, router.isRunning else {
            return
        }
        if preparationActivity.record() {
            router.emit(.invalidatePreparation)
        }
    }

    /// A special mode entered in this decision ends the input burst right here, not when main gets to `pause()`:
    /// the first user input decided after the entry revokes (cancels hints) even if a burst was open before.
    private func endInputBurstOnModeEntry(since generation: UInt64, _ router: InputRouter) {
        guard router.generation != generation, router.mode.isSpecial else {
            return
        }
        preparationActivity.endBurst()
    }

    /// Runs one routing step and moves its effects into the queue *inside* the lock, so effects of concurrent
    /// producers keep decision order. Lock order is always router → queue.
    private func withRouter<Value>(_ body: (inout InputRouter) -> Value) -> Value {
        let (value, needsDrain) = state.withLock { router -> (Value, Bool) in
            let value = body(&router)
            guard !router.outbox.isEmpty else {
                return (value, false)
            }
            let needsDrain = effects.enqueue(&router.outbox)
            return (value, needsDrain)
        }
        if needsDrain {
            effects.requestDrain()
        }
        return value
    }
}

// MARK: - InputEffectQueue

/// FIFO from the router to the MainActor. Producers append under a short lock; the first append after a drain
/// asks the scheduler for one main hop, so a burst of events under main load costs one hop, not one per event.
nonisolated final class InputEffectQueue: Sendable {
    // MARK: - Lifecycle

    /// `onReady` runs on the producer's thread, outside every lock, when main should drain.
    init(onReady: @escaping @Sendable () -> Void) {
        self.onReady = onReady
    }

    // MARK: - Internal

    var isEmpty: Bool {
        buffer.withLock { $0.pending.isEmpty }
    }

    /// Moves `effects` into the queue (keeps the caller's capacity). True when the caller must `requestDrain()`.
    func enqueue(_ effects: inout [StampedEffect]) -> Bool {
        let enqueuedAt = DispatchTime.now().uptimeNanoseconds
        let needsDrain = buffer.withLock { buffer -> Bool in
            buffer.pending.append(contentsOf: effects)
            if buffer.oldestEnqueuedAt == nil {
                buffer.oldestEnqueuedAt = enqueuedAt
            }
            guard !buffer.drainRequested else {
                return false
            }
            buffer.drainRequested = true
            return true
        }
        effects.removeAll(keepingCapacity: true)
        return needsDrain
    }

    func requestDrain() {
        onReady()
    }

    /// Main: swaps everything queued into `batch` (whose old contents are discarded). Returns when the oldest
    /// effect was queued (uptime ns), for the effect-latency signpost.
    @discardableResult
    func take(into batch: inout [StampedEffect]) -> UInt64? {
        batch.removeAll(keepingCapacity: true)
        return buffer.withLock { buffer -> UInt64? in
            swap(&buffer.pending, &batch)
            buffer.drainRequested = false
            defer { buffer.oldestEnqueuedAt = nil }
            return buffer.oldestEnqueuedAt
        }
    }

    func discardAll() {
        buffer.withLock { buffer in
            buffer.pending.removeAll(keepingCapacity: true)
            buffer.oldestEnqueuedAt = nil
        }
    }

    // MARK: - Private

    private struct Buffer {
        var pending: [StampedEffect] = []
        var drainRequested = false
        var oldestEnqueuedAt: UInt64?
    }

    private let buffer = Mutex(Buffer())
    private let onReady: @Sendable () -> Void
}
