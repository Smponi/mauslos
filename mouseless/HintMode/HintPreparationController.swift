import AppKit
import Synchronization

// MARK: - HintPreparationEpoch

/// Observer callbacks revoke commit authority immediately, even before their MainActor task runs.
nonisolated final class HintPreparationEpoch: Sendable {
    // MARK: - Internal

    var value: UInt64 {
        storage.withLock { $0 }
    }

    func advance() {
        storage.withLock { $0 &+= 1 }
    }

    // MARK: - Private

    private let storage = Mutex<UInt64>(0)
}

// MARK: - PreparationActivity

/// A burst of invalidating events as one value shared by their producer and preparation's quiet timer. The event
/// tap records user input (mouse, passed key-downs) without a main hop; the AX callback records content
/// notifications in a second instance (`HintPreparationChangeInbox`). Only the first event of a burst returns true,
/// and the caller revokes preparation once. The quiet timer closes the burst when nothing happened for the quiet
/// period (ADR 0011).
nonisolated final class PreparationActivity: Sendable {
    // MARK: - Lifecycle

    init(now: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }) {
        self.now = now
    }

    // MARK: - Internal

    let now: @Sendable () -> UInt64

    /// Uptime ns of the latest recorded event (0 = never).
    var lastActivity: UInt64 {
        state.withLock { $0.last }
    }

    /// Records one event. True when it opens a burst (the caller revokes preparation, once per burst).
    func record() -> Bool {
        let time = now()
        return state.withLock { state in
            state.last = time
            guard !state.isBurstOpen else {
                return false
            }
            state.isBurstOpen = true
            return true
        }
    }

    /// Closes the burst if nothing was recorded for `quietPeriod` ns up to `time`. Atomic with `record`.
    func settleIfQuiet(quietPeriod: UInt64, at time: UInt64) -> Bool {
        state.withLock { state in
            guard time >= state.last &+ quietPeriod else {
                return false
            }
            state.isBurstOpen = false
            return true
        }
    }

    /// Hint activation pauses preparation: the next event must revoke again (it cancels visible hints).
    func endBurst() {
        state.withLock { $0.isBurstOpen = false }
    }

    // MARK: - Private

    private struct State {
        var last: UInt64 = 0
        var isBurstOpen = false
    }

    private let state = Mutex(State())
}

// MARK: - HintPreparationController

@MainActor
final class HintPreparationController {
    // MARK: - Lifecycle

    init(
        access: any AccessibilityAccessing,
        workspace: any WorkspaceApplicationProviding,
        settings: any SettingsProviding,
        observer: any AccessibilityChangeObserving,
        monitor: (any HintPreparationMonitoring)? = nil,
        delay: Duration = .milliseconds(250),
        activity: PreparationActivity = PreparationActivity(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.access = access
        self.workspace = workspace
        self.settings = settings
        self.observer = observer
        self.monitor = monitor ?? SystemHintPreparationMonitor()
        self.delay = delay
        self.activity = activity
        changes = HintPreparationChangeInbox(content: PreparationActivity(now: activity.now))
        self.sleep = sleep
        let components = delay.components
        quietPeriod = UInt64(max(0, components.seconds)) * 1_000_000_000 +
            UInt64(max(0, components.attoseconds) / 1_000_000_000)
    }

    // MARK: - Internal

    /// Shared with the event tap (mouse input and passed key-downs feed it without a main hop).
    let activity: PreparationActivity
    var onPrepared: ((ScanSnapshot) -> Void)?
    var onInvalidated: ((AccessibilityChange) -> Void)?
    private(set) var lastActivationUsedPreparation = false
    private(set) var ticket: PreparedHintScan?
    /// Timers started: one per quiet period, however many invalidations arrive meanwhile.
    private(set) var scheduledPreparationCount = 0

    var activationIsCurrent: Bool {
        activationEpoch == interactionEpoch.value
    }

    /// Preparation revision: advances on every invalidation, synchronously in the AX callback (diagnostics, tests).
    var revision: UInt64 {
        epoch.value
    }

    func start() {
        guard !running else {
            return
        }
        running = true
        monitor.start { [weak self] in self?.invalidate() }
        invalidate()
    }

    func stop() {
        running = false
        paused = false
        epoch.advance()
        interactionEpoch.advance()
        monitor.stop()
        cancelPending()
        ticket = nil
        onInvalidated?(.context)
        observationGeneration &+= 1
        let generation = observationGeneration
        observedPID = nil
        launch { [observer, observationToken, access] in
            await observer.stop(token: observationToken, generation: generation)
            await access.releaseHintResources()
        }
    }

    /// Revokes the current ticket at once; the next preparation starts after `delay` of quiet (no further
    /// invalidation, no mouse activity). Invalidations during the wait only move the deadline — no task churn.
    func invalidate(_ change: AccessibilityChange = .context) {
        epoch.advance()
        if change == .context {
            interactionEpoch.advance()
        }
        if !isPendingWaiting {
            // A preparation already past its quiet wait is stale now; start over.
            cancelPending()
        }
        lastInvalidation = activity.now()
        discardTicket()
        onInvalidated?(change)
        schedule()
    }

    /// Ends the input burst (the next mouse event or passed key revokes the interaction). The content burst stays:
    /// content never revokes an interaction, activation checks the epoch itself, and `resume()` invalidates.
    func pause() {
        activationEpoch = interactionEpoch.value
        paused = true
        cancelPending()
        activity.endBurst()
    }

    func resume() {
        paused = false
        invalidate()
    }

    func scan(_ request: ScanRequest) async throws -> ScanSnapshot {
        let expectedInteraction = activationEpoch ?? interactionEpoch.value
        let expectedPreparation = epoch.value
        lastActivationUsedPreparation = false
        if let ticket {
            if let snapshot = try await access.refreshHints(request, preparation: ticket.token) {
                try checkInteraction(expectedInteraction)
                if epoch.value == expectedPreparation {
                    lastActivationUsedPreparation = true
                    return snapshot
                }
            }
        }
        try checkInteraction(expectedInteraction)
        let snapshot = try await access.scan(request)
        try checkInteraction(expectedInteraction)
        return snapshot
    }

    func drain() async {
        while !tasks.isEmpty {
            for task in Array(tasks.values) {
                await task.value
            }
        }
    }

    // MARK: - Private

    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let settings: any SettingsProviding
    private let observer: any AccessibilityChangeObserving
    private let monitor: any HintPreparationMonitoring
    private let delay: Duration
    private let quietPeriod: UInt64
    private let sleep: @Sendable (Duration) async throws -> Void
    private let epoch = HintPreparationEpoch()
    private let interactionEpoch = HintPreparationEpoch()
    private let changes: HintPreparationChangeInbox
    private let observationToken = UUID()
    private var observationGeneration: UInt64 = 0
    private var observedPID: pid_t?
    private var activationEpoch: UInt64?
    private var running = false
    private var paused = false
    private var pendingTask: Task<Void, Never>?
    private var pendingToken: UInt64 = 0
    private var isPendingWaiting = false
    private var lastInvalidation: UInt64 = 0
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private func schedule() {
        guard running, !paused, settings.hintModeEnabled, pendingTask == nil else {
            return
        }
        scheduledPreparationCount += 1
        pendingToken &+= 1
        let token = pendingToken
        isPendingWaiting = true
        pendingTask = launch { [weak self] in
            do {
                try await self?.waitForQuiet()
                self?.isPendingWaiting = false
                try await self?.prepare()
            } catch { /* A failed speculative preparation leaves activation on the fresh-scan path. */ }
            self?.finishPending(token)
        }
    }

    /// Sleeps until no invalidation, no user input and no content notification happened for the quiet period,
    /// then closes both bursts (a later event opens a new one and revokes again). Each settle is atomic with its
    /// `record`; between the two, an event either keeps its burst open (loop) or opens a new one after it closed
    /// (one redundant invalidation) — never a missed one.
    private func waitForQuiet() async throws {
        let content = changes.content
        while true {
            try Task.checkCancellation()
            let deadline = max(lastInvalidation, activity.lastActivity, content.lastActivity) &+ quietPeriod
            let time = activity.now()
            if time >= deadline {
                let inputSettled = activity.settleIfQuiet(quietPeriod: quietPeriod, at: time)
                let contentSettled = content.settleIfQuiet(quietPeriod: quietPeriod, at: time)
                if inputSettled, contentSettled {
                    return
                }
            }
            try await sleep(.nanoseconds(Int64(clamping: deadline > time ? deadline - time : 1)))
        }
    }

    private func prepare() async throws {
        let expectedEpoch = epoch.value
        // Hint Mode may have been turned off while the quiet timer waited; turning it on invalidates again.
        guard settings.hintModeEnabled, let app = workspace.frontmostApplication(),
              app.pid != ProcessInfo.processInfo.processIdentifier,
              await observe(app.pid)
        else {
            return
        }
        try checkEpoch(expectedEpoch)
        let request = ScanRequestFactory.make(
            application: app, scope: .hints, settings: settings, generation: expectedEpoch,
            timeout: .seconds(2)
        )
        guard let prepared = try await access.prepareHints(request) else {
            return
        }
        guard !Task.isCancelled, epoch.value == expectedEpoch, running, !paused, settings.hintModeEnabled,
              workspace.frontmostApplication() == app
        else {
            await access.discardPreparedHints(prepared.token)
            return
        }
        ticket = prepared
        onPrepared?(prepared.preview)
    }

    private func finishPending(_ token: UInt64) {
        guard token == pendingToken else {
            return
        }
        pendingTask = nil
        isPendingWaiting = false
    }

    private func observe(_ pid: pid_t) async -> Bool {
        if observedPID == pid {
            return true
        }
        observationGeneration &+= 1
        let status = await observer.watch(
            token: observationToken, pid: pid, generation: observationGeneration, kind: .hintPreparation
        ) { [weak self, epoch, interactionEpoch, changes] change in
            // Revocation is synchronous for every notification; only the main hop is coalesced.
            epoch.advance()
            if change == .context {
                interactionEpoch.advance()
            }
            if changes.post(change) {
                Task { @MainActor [weak self] in self?.deliverChanges() }
            }
        }
        guard !Task.isCancelled, status == .active else {
            return false
        }
        observedPID = pid
        return true
    }

    /// The coalesced hop of `observe`'s callback.
    private func deliverChanges() {
        if let change = changes.take() {
            invalidate(change)
        }
    }

    private func checkEpoch(_ expected: UInt64) throws {
        guard !Task.isCancelled, epoch.value == expected else {
            throw AccessibilityScanError.cancelled
        }
    }

    private func checkInteraction(_ expected: UInt64) throws {
        guard !Task.isCancelled, interactionEpoch.value == expected else {
            throw AccessibilityScanError.cancelled
        }
    }

    private func discardTicket() {
        guard let ticket else {
            return
        }
        self.ticket = nil
        launch { [access] in await access.discardPreparedHints(ticket.token) }
    }

    private func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingToken &+= 1
        isPendingWaiting = false
    }

    @discardableResult
    private func launch(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task { [weak self] in
            await operation()
            self?.tasks[id] = nil
        }
        tasks[id] = task
        return task
    }
}
