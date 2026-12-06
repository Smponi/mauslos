import Foundation

// MARK: - SecureFocusClock

nonisolated protocol SecureFocusClock: Sendable {
    func now() -> ContinuousClock.Instant
    func sleep(for duration: Duration) async throws
}

// MARK: - ContinuousSecureFocusClock

nonisolated struct ContinuousSecureFocusClock: SecureFocusClock {
    func now() -> ContinuousClock.Instant {
        ContinuousClock().now
    }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

// MARK: - SecureFocusKnowledge

nonisolated enum SecureFocusKnowledge: Equatable, Sendable {
    case unknown
    case secure
    case nonSecure
}

// MARK: - SecureFocusObservationState

nonisolated enum SecureFocusObservationState: Equatable, Sendable {
    case stopped
    case registering
    case active
    case recovering
}

// MARK: - SecureFocusMetrics

nonisolated struct SecureFocusMetrics: Equatable, Sendable {
    var registrationAttempts = 0
    var registrationFailures = 0
    var observerEvents = 0
    var focusReadRequests = 0
    var focusReadCompletions = 0
    var coalescedRefreshes = 0
    var staleResults = 0
    var watchdogRecoveries = 0
    var retryAttempts = 0
}

// MARK: - SecureFocusSnapshot

nonisolated struct SecureFocusSnapshot: Equatable, Sendable {
    let pid: pid_t?
    let generation: UInt64
    let knowledge: SecureFocusKnowledge
    let observationState: SecureFocusObservationState
    let isInterceptionActive: Bool
    let mustBlockInterception: Bool
    let metrics: SecureFocusMetrics
}

// MARK: - SecureFocusPolicy

nonisolated struct SecureFocusPolicy: Sendable {
    // MARK: - Lifecycle

    init(
        trustDuration: Duration = .seconds(30),
        retryDelays: [Duration] = [
            .seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30), .seconds(60),
        ]
    ) {
        self.trustDuration = trustDuration
        self.retryDelays = retryDelays
    }

    // MARK: - Internal

    let trustDuration: Duration
    let retryDelays: [Duration]

    func retryDelay(at attempt: Int) -> Duration {
        guard !retryDelays.isEmpty else {
            return .seconds(60)
        }
        return retryDelays[min(attempt, retryDelays.count - 1)]
    }
}

// MARK: - SecureFocusMonitor

/// Owns VIM secure-focus observation. Unknown or untrusted value state always blocks interception.
@MainActor
final class SecureFocusMonitor {
    // MARK: - Lifecycle

    init(
        access: any AccessibilityFocusReading,
        observer: any AccessibilityChangeObserving,
        clock: any SecureFocusClock = ContinuousSecureFocusClock(),
        policy: SecureFocusPolicy = SecureFocusPolicy()
    ) {
        self.access = access
        self.observer = observer
        self.clock = clock
        self.policy = policy
    }

    deinit {
        registrationTask?.cancel()
        focusReadTask?.cancel()
        watchdogTask?.cancel()
        retryTask?.cancel()
        stopTask?.cancel()
        generation &+= 1
        stateStore.begin(generation: generation, pid: nil)
        let stopGeneration = generation
        let observationToken = token
        let observer = observer
        Task {
            await observer.stop(token: observationToken, generation: stopGeneration)
        }
    }

    // MARK: - Internal

    var snapshot: SecureFocusSnapshot {
        let value = stateStore.snapshot(now: clock.now())
        return SecureFocusSnapshot(
            pid: value.pid,
            generation: value.generation,
            knowledge: value.knowledge,
            observationState: observationState,
            isInterceptionActive: isInterceptionActive,
            mustBlockInterception: value.mustBlock,
            metrics: metrics
        )
    }

    func start(pid: pid_t?) {
        beginSession(pid: pid, preserveInterception: false)
    }

    func stop() {
        cancelTasks()
        generation &+= 1
        pid = nil
        isInterceptionActive = false
        observationState = .stopped
        stateStore.begin(generation: generation, pid: nil)
        let stopGeneration = generation
        let observationToken = token
        stopTask = Task { [observer] in
            await observer.stop(token: observationToken, generation: stopGeneration)
        }
    }

    func drain() async {
        retainForDrain(stopTask)
        stopTask = nil
        let pending = drainingTasks
        drainingTasks = []
        for task in pending {
            await task.value
        }
    }

    func prepareForInterception() -> Bool {
        guard !stateStore.mustBlock(now: clock.now()) else {
            recoverIfNeeded()
            return false
        }
        isInterceptionActive = true
        scheduleWatchdog()
        return true
    }

    func endInterception() {
        isInterceptionActive = false
        watchdogTask?.cancel()
        watchdogTask = nil
    }

    func mustBlockInterception() -> Bool {
        let mustBlock = stateStore.mustBlock(now: clock.now())
        if mustBlock {
            recoverIfNeeded()
        }
        return mustBlock
    }

    // MARK: - Private

    private struct SessionIdentity: Equatable {
        let pid: pid_t
        let generation: UInt64
    }

    private struct FocusReadIdentity: Equatable {
        let session: SessionIdentity
        let revision: UInt64
    }

    private let access: any AccessibilityFocusReading
    private let observer: any AccessibilityChangeObserving
    private let clock: any SecureFocusClock
    private let policy: SecureFocusPolicy
    private let stateStore = SecureFocusStateStore()
    private let token = UUID()

    private var pid: pid_t?
    private var generation: UInt64 = 0
    private var refreshRevision: UInt64 = 0
    private var retryAttempt = 0
    private var observationState: SecureFocusObservationState = .stopped
    private var isInterceptionActive = false
    private var pendingRefresh = false
    private var metrics = SecureFocusMetrics()
    private var registrationTask: Task<Void, Never>?
    private var registrationIdentity: SessionIdentity?
    private var focusReadTask: Task<Void, Never>?
    private var focusReadIdentity: FocusReadIdentity?
    private var watchdogTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var drainingTasks: [Task<Void, Never>] = []
}

// MARK: - SecureFocusMonitor + Observation Lifecycle

extension SecureFocusMonitor {
    private func beginSession(pid: pid_t?, preserveInterception: Bool) {
        cancelTasks()
        generation &+= 1
        refreshRevision &+= 1
        self.pid = pid
        isInterceptionActive = preserveInterception
        retryAttempt = 0
        pendingRefresh = false
        stateStore.begin(generation: generation, pid: pid)

        guard let pid else {
            observationState = .stopped
            stopObserver()
            return
        }
        registerObserver(pid: pid, generation: generation)
    }

    private func registerObserver(pid: pid_t, generation expectedGeneration: UInt64) {
        observationState = .registering
        metrics.registrationAttempts += 1
        let observationToken = token
        let callback = SecureFocusObservationCallback(
            monitor: self,
            stateStore: stateStore,
            pid: pid,
            generation: expectedGeneration
        )
        registrationIdentity = SessionIdentity(pid: pid, generation: expectedGeneration)
        registrationTask = Task { [weak self, observer, callback] in
            let status = await observer.watch(
                token: observationToken,
                pid: pid,
                generation: expectedGeneration,
                kind: .focus
            ) { _ in callback.receive() }
            guard !Task.isCancelled else {
                return
            }
            self?.registrationCompleted(status, pid: pid, generation: expectedGeneration)
        }
    }

    private func registrationCompleted(
        _ status: AccessibilityObservationStatus,
        pid: pid_t,
        generation expectedGeneration: UInt64
    ) {
        let identity = SessionIdentity(pid: pid, generation: expectedGeneration)
        guard registrationIdentity == identity else {
            metrics.staleResults += 1
            return
        }
        registrationTask = nil
        registrationIdentity = nil
        guard isCurrent(pid: pid, generation: expectedGeneration) else {
            metrics.staleResults += 1
            return
        }
        switch status {
        case .active:
            observationState = .active
            stateStore.markObserverActive(generation: expectedGeneration, pid: pid)
            requestRefresh(invalidate: true)
        case .unavailable:
            metrics.registrationFailures += 1
            observationState = .recovering
            scheduleRetry(pid: pid, generation: expectedGeneration)
        case .superseded:
            metrics.staleResults += 1
        }
    }

    func observerDidChange(pid: pid_t, generation expectedGeneration: UInt64) {
        guard isCurrent(pid: pid, generation: expectedGeneration) else {
            metrics.staleResults += 1
            return
        }
        metrics.observerEvents += 1
        requestRefresh(invalidate: true)
    }

    private func requestRefresh(invalidate: Bool) {
        guard let pid, observationState == .active else {
            return
        }
        refreshRevision &+= 1
        if invalidate {
            stateStore.invalidate(generation: generation, pid: pid)
        }
        guard focusReadTask == nil else {
            pendingRefresh = true
            metrics.coalescedRefreshes += 1
            return
        }
        launchRefresh(pid: pid, generation: generation, revision: refreshRevision)
    }

    private func launchRefresh(pid: pid_t, generation expectedGeneration: UInt64, revision: UInt64) {
        metrics.focusReadRequests += 1
        focusReadIdentity = FocusReadIdentity(
            session: SessionIdentity(pid: pid, generation: expectedGeneration),
            revision: revision
        )
        focusReadTask = Task { [weak self, access] in
            let role = await access.focusedRole(for: pid)
            guard !Task.isCancelled else {
                return
            }
            self?.refreshCompleted(role, pid: pid, generation: expectedGeneration, revision: revision)
        }
    }

    private func refreshCompleted(
        _ role: String?,
        pid: pid_t,
        generation expectedGeneration: UInt64,
        revision: UInt64
    ) {
        let identity = FocusReadIdentity(
            session: SessionIdentity(pid: pid, generation: expectedGeneration),
            revision: revision
        )
        guard focusReadIdentity == identity else {
            metrics.staleResults += 1
            return
        }
        focusReadTask = nil
        focusReadIdentity = nil
        guard isCurrent(pid: pid, generation: expectedGeneration) else {
            metrics.staleResults += 1
            return
        }
        metrics.focusReadCompletions += 1
        if revision != refreshRevision || pendingRefresh {
            metrics.staleResults += 1
            pendingRefresh = false
            launchRefresh(pid: pid, generation: expectedGeneration, revision: refreshRevision)
            return
        }
        guard let role, !role.isEmpty else {
            stateStore.invalidate(generation: expectedGeneration, pid: pid)
            observationState = .recovering
            scheduleRetry(pid: pid, generation: expectedGeneration)
            return
        }
        stateStore.commit(
            role: role,
            validUntil: clock.now().advanced(by: policy.trustDuration),
            generation: expectedGeneration,
            pid: pid
        )
        retryAttempt = 0
        if isInterceptionActive {
            scheduleWatchdog()
        }
    }

    private func scheduleWatchdog() {
        watchdogTask?.cancel()
        guard isInterceptionActive,
              let pid,
              let delay = stateStore.validityRemaining(now: clock.now()),
              delay > .zero
        else {
            return
        }
        let expectedGeneration = generation
        watchdogTask = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: delay)
                guard !Task.isCancelled else {
                    return
                }
                self?.watchdogExpired(pid: pid, generation: expectedGeneration)
            } catch {
                // Cancellation transfers recovery ownership to a newer session or focus event.
            }
        }
    }

    private func watchdogExpired(pid: pid_t, generation expectedGeneration: UInt64) {
        watchdogTask = nil
        guard isCurrent(pid: pid, generation: expectedGeneration), isInterceptionActive else {
            return
        }
        metrics.watchdogRecoveries += 1
        beginSession(pid: pid, preserveInterception: true)
    }

    private func scheduleRetry(pid: pid_t, generation expectedGeneration: UInt64) {
        retryTask?.cancel()
        let delay = policy.retryDelay(at: retryAttempt)
        retryAttempt += 1
        retryTask = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: delay)
                guard !Task.isCancelled else {
                    return
                }
                self?.retryRegistration(pid: pid, generation: expectedGeneration)
            } catch {
                // Cancellation transfers recovery ownership to a newer session.
            }
        }
    }

    private func retryRegistration(pid: pid_t, generation expectedGeneration: UInt64) {
        retryTask = nil
        guard isCurrent(pid: pid, generation: expectedGeneration) else {
            return
        }
        metrics.retryAttempts += 1
        registerObserver(pid: pid, generation: expectedGeneration)
    }

    private func recoverIfNeeded() {
        guard stateStore.needsRecovery(now: clock.now()),
              let pid,
              observationState == .active,
              focusReadTask == nil,
              registrationTask == nil
        else {
            return
        }
        beginSession(pid: pid, preserveInterception: isInterceptionActive)
    }

    private func isCurrent(pid: pid_t, generation: UInt64) -> Bool {
        self.pid == pid && self.generation == generation
    }

    private func stopObserver() {
        let stopGeneration = generation
        let observationToken = token
        stopTask = Task { [observer] in
            await observer.stop(token: observationToken, generation: stopGeneration)
        }
    }

    private func cancelTasks() {
        retainForDrain(registrationTask)
        retainForDrain(focusReadTask)
        retainForDrain(watchdogTask)
        retainForDrain(retryTask)
        retainForDrain(stopTask)
        registrationTask?.cancel()
        focusReadTask?.cancel()
        watchdogTask?.cancel()
        retryTask?.cancel()
        stopTask?.cancel()
        registrationTask = nil
        registrationIdentity = nil
        focusReadTask = nil
        focusReadIdentity = nil
        watchdogTask = nil
        retryTask = nil
        stopTask = nil
    }

    private func retainForDrain(_ task: Task<Void, Never>?) {
        if let task {
            drainingTasks.append(task)
        }
    }
}
