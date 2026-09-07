@testable import mouseless
import Synchronization
import XCTest

// MARK: - SecureFocusMonitorTests

final class SecureFocusMonitorTests: XCTestCase {
    @MainActor
    func testStableObservedFocusDoesNotPollEveryHalfSecond() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture()
        let clock = TestSecureFocusClock()
        let monitor = SecureFocusMonitor(
            access: access,
            observer: observer,
            clock: clock,
            policy: .init(trustDuration: .seconds(30))
        )

        monitor.start(pid: 42)
        try await eventually { await access.readCount == 1 }
        XCTAssertTrue(monitor.prepareForInterception())
        try await eventually { clock.pendingSleepCount == 1 }

        for _ in 0..<59 {
            clock.advance(by: .milliseconds(500))
            await Task.yield()
        }

        let stableReadCount = await access.readCount
        XCTAssertEqual(stableReadCount, 1)
        XCTAssertEqual(monitor.snapshot.metrics.focusReadRequests, 1)

        clock.advance(by: .milliseconds(500))
        try await eventually { await access.readCount == 2 }

        XCTAssertEqual(monitor.snapshot.metrics.watchdogRecoveries, 1)
        monitor.stop()
    }

    @MainActor
    func testObserverEventsInvalidateImmediatelyAndCoalesceToOneTrailingRead() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture()
        let monitor = SecureFocusMonitor(access: access, observer: observer)

        monitor.start(pid: 42)
        try await eventually { monitor.snapshot.knowledge == .nonSecure }
        await access.suspendReads()

        await observer.emitChange(pid: 42)
        try await eventually { await access.readCount == 2 }
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)

        await observer.emitChange(pid: 42)
        await observer.emitChange(pid: 42)
        let readsWhileBlocked = await access.readCount
        XCTAssertEqual(readsWhileBlocked, 2)

        await access.resumeNext(role: "AXTextField")
        try await eventually { await access.readCount == 3 }
        await access.resumeNext(role: "AXSecureTextField")
        try await eventually { monitor.snapshot.knowledge == .secure }

        XCTAssertEqual(monitor.snapshot.metrics.observerEvents, 3)
        XCTAssertEqual(monitor.snapshot.metrics.coalescedRefreshes, 2)
        XCTAssertEqual(monitor.snapshot.metrics.staleResults, 1)
        monitor.stop()
    }

    @MainActor
    func testPIDChangeRejectsOldObserverEventsAndLateRoleResults() async throws {
        let access = FocusRoleAccessFixture(roles: [:])
        let observer = FocusObserverFixture()
        let monitor = SecureFocusMonitor(access: access, observer: observer)
        await access.suspendReads()

        monitor.start(pid: 42)
        try await eventually { await access.readCount == 1 }
        let oldGeneration = monitor.snapshot.generation

        monitor.start(pid: 84)
        try await eventually { await access.readCount == 2 }
        let currentGeneration = monitor.snapshot.generation
        XCTAssertNotEqual(currentGeneration, oldGeneration)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)

        await observer.emitChange(pid: 42, generation: oldGeneration)
        await access.resumeNext(role: "AXTextField")
        await Task.yield()

        XCTAssertEqual(monitor.snapshot.pid, 84)
        XCTAssertEqual(monitor.snapshot.knowledge, .unknown)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)

        await access.resumeNext(role: "AXSecureTextField")
        try await eventually { monitor.snapshot.knowledge == .secure }
        let readPIDs = await access.readPIDs
        XCTAssertEqual(readPIDs, [42, 84])
        XCTAssertGreaterThanOrEqual(monitor.snapshot.metrics.staleResults, 1)
        monitor.stop()
    }

    @MainActor
    func testStopCancelsInFlightRefreshAndRemovesObservation() async throws {
        let access = FocusRoleAccessFixture(roles: [:])
        let observer = FocusObserverFixture()
        let monitor = SecureFocusMonitor(access: access, observer: observer)
        await access.suspendReads()

        monitor.start(pid: 42)
        try await eventually { await access.readCount == 1 }
        monitor.stop()
        try await eventually { await observer.stopCount == 1 }

        await access.resumeNext(role: "AXTextField")
        await Task.yield()

        XCTAssertEqual(monitor.snapshot.observationState, .stopped)
        XCTAssertEqual(monitor.snapshot.knowledge, .unknown)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        let activeObservationCount = await observer.activeObservationCount
        XCTAssertEqual(activeObservationCount, 0)
    }

    @MainActor
    func testDeinitStopsObservationWithoutRetainingMonitor() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture()
        var monitor: SecureFocusMonitor? = SecureFocusMonitor(access: access, observer: observer)
        weak var weakMonitor: SecureFocusMonitor?
        weakMonitor = monitor

        monitor?.start(pid: 42)
        try await eventually { await access.readCount == 1 }
        monitor = nil

        XCTAssertNil(weakMonitor)
        try await eventually { await observer.stopCount == 1 }
        let activeObservationCount = await observer.activeObservationCount
        XCTAssertEqual(activeObservationCount, 0)
    }

    @MainActor
    func testObserverFailureStaysFailClosedAndRetriesWithBoundedBackoff() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture(statuses: [.unavailable, .active])
        let clock = TestSecureFocusClock()
        let monitor = SecureFocusMonitor(
            access: access,
            observer: observer,
            clock: clock,
            policy: .init(trustDuration: .seconds(30), retryDelays: [.seconds(1)])
        )

        monitor.start(pid: 42)
        try await eventually { monitor.snapshot.metrics.registrationFailures == 1 }

        XCTAssertEqual(monitor.snapshot.observationState, .recovering)
        XCTAssertEqual(monitor.snapshot.knowledge, .unknown)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        XCTAssertFalse(monitor.prepareForInterception())
        let failedRegistrationReads = await access.readCount
        XCTAssertEqual(failedRegistrationReads, 0)
        try await eventually { clock.pendingSleepCount == 1 }

        clock.advance(by: .seconds(1))
        try await eventually { monitor.snapshot.knowledge == .nonSecure }

        let registrationAttemptCount = await observer.registrationAttemptCount
        XCTAssertEqual(registrationAttemptCount, 2)
        XCTAssertEqual(monitor.snapshot.metrics.retryAttempts, 1)
        XCTAssertEqual(monitor.snapshot.metrics.focusReadRequests, 1)
        XCTAssertTrue(monitor.prepareForInterception())
        monitor.stop()
    }

    @MainActor
    func testRepeatedObserverFailureCapsRetryFrequencyAtOneMinute() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture(statuses: [.unavailable])
        let clock = TestSecureFocusClock()
        let monitor = SecureFocusMonitor(access: access, observer: observer, clock: clock)

        monitor.start(pid: 42)
        try await eventually { clock.pendingSleepDurations == [.seconds(1)] }

        for expectedDelay in [2, 4, 8, 16, 30, 60, 60] {
            guard let pendingDelay = clock.pendingSleepDurations.first else {
                return XCTFail("Recovery retry was not scheduled")
            }
            clock.advance(by: pendingDelay)
            try await eventually { clock.pendingSleepDurations == [.seconds(expectedDelay)] }
            XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        }

        XCTAssertEqual(monitor.snapshot.metrics.registrationFailures, 8)
        XCTAssertEqual(monitor.snapshot.metrics.retryAttempts, 7)
        XCTAssertEqual(monitor.snapshot.metrics.focusReadRequests, 0)
        monitor.stop()
    }

    @MainActor
    func testRepeatedRoleReadFailureRemainsFailClosedAndAdvancesBackoff() async throws {
        let access = FocusRoleAccessFixture(roles: [:])
        let observer = FocusObserverFixture()
        let clock = TestSecureFocusClock()
        let monitor = SecureFocusMonitor(access: access, observer: observer, clock: clock)

        monitor.start(pid: 42)
        try await eventually { clock.pendingSleepDurations == [.seconds(1)] }

        XCTAssertEqual(monitor.snapshot.observationState, .recovering)
        XCTAssertEqual(monitor.snapshot.knowledge, .unknown)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        XCTAssertFalse(monitor.prepareForInterception())

        clock.advance(by: .seconds(1))
        try await eventually { clock.pendingSleepDurations == [.seconds(2)] }

        XCTAssertEqual(monitor.snapshot.metrics.focusReadRequests, 2)
        XCTAssertEqual(monitor.snapshot.metrics.focusReadCompletions, 2)
        XCTAssertEqual(monitor.snapshot.metrics.retryAttempts, 1)
        XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        monitor.stop()
    }

    @MainActor
    func testTrustExpiryBlocksBeforeLostNotificationWatchdogReads() async throws {
        let access = FocusRoleAccessFixture(roles: [42: "AXTextField"])
        let observer = FocusObserverFixture()
        let clock = TestSecureFocusClock()
        let monitor = SecureFocusMonitor(
            access: access,
            observer: observer,
            clock: clock,
            policy: .init(trustDuration: .seconds(30))
        )

        monitor.start(pid: 42)
        try await eventually { monitor.snapshot.knowledge == .nonSecure }
        XCTAssertTrue(monitor.prepareForInterception())
        try await eventually { clock.pendingSleepCount == 1 }

        clock.advance(by: .seconds(30))

        XCTAssertTrue(monitor.snapshot.mustBlockInterception)
        try await eventually { monitor.snapshot.metrics.watchdogRecoveries == 1 }
        try await eventually { await access.readCount == 2 }
        XCTAssertEqual(monitor.snapshot.knowledge, .nonSecure)
        monitor.stop()
    }

    @MainActor
    func testMonitorUsesPIDBoundFocusProfileOffMainThread() async throws {
        let focused = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(role: "AXTextField"))
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication"))
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, focusedNode: focused, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let observer = FocusObserverFixture()
        let monitor = SecureFocusMonitor(access: scanner, observer: observer)

        monitor.start(pid: 4242)
        try await eventually { monitor.snapshot.knowledge == .nonSecure }

        XCTAssertEqual(recorder.applicationPIDs, [4242])
        XCTAssertEqual(recorder.recordedPlans, [.focus])
        XCTAssertEqual(recorder.mainThreadAXCalls, 0)
        monitor.stop()
    }
}

// MARK: - FocusRoleAccessFixture

private actor FocusRoleAccessFixture: AccessibilityFocusReading {
    // MARK: - Lifecycle

    init(roles: [pid_t: String?]) {
        self.roles = roles
    }

    // MARK: - Internal

    var readCount: Int {
        reads.count
    }

    var readPIDs: [pid_t] {
        reads
    }

    func focusedRole(for pid: pid_t) async -> String? {
        reads.append(pid)
        if suspendFutureReads {
            return await withCheckedContinuation { continuation in
                suspendedReads.append(continuation)
            }
        }
        return roles[pid, default: nil]
    }

    func suspendReads() {
        suspendFutureReads = true
    }

    func resumeNext(role: String?) {
        guard !suspendedReads.isEmpty else {
            return
        }
        suspendedReads.removeFirst().resume(returning: role)
    }

    // MARK: - Private

    private let roles: [pid_t: String?]
    private var reads: [pid_t] = []
    private var suspendFutureReads = false
    private var suspendedReads: [CheckedContinuation<String?, Never>] = []
}

// MARK: - FocusObserverFixture

private actor FocusObserverFixture: AccessibilityChangeObserving {
    // MARK: - Lifecycle

    init(statuses: [AccessibilityObservationStatus] = [.active]) {
        self.statuses = statuses.isEmpty ? [.active] : statuses
    }

    // MARK: - Internal

    var stopCount: Int {
        stops
    }

    var activeObservationCount: Int {
        observations.count
    }

    var registrationAttemptCount: Int {
        registrationAttempts
    }

    func watch(
        token: UUID,
        pid: pid_t,
        generation: UInt64,
        kind _: AccessibilityObservationKind,
        onChange: @escaping @Sendable (AccessibilityChange) -> Void
    )
        -> AccessibilityObservationStatus {
        let status = statuses[min(registrationAttempts, statuses.count - 1)]
        registrationAttempts += 1
        guard status == .active else {
            return status
        }
        let observation = Observation(pid: pid, generation: generation, onChange: onChange)
        observations[token] = observation
        registrationHistory.append(observation)
        return .active
    }

    func stop(token: UUID, generation: UInt64) {
        stops += 1
        guard let observation = observations[token], observation.generation <= generation else {
            return
        }
        observations[token] = nil
    }

    func emitChange(pid: pid_t) {
        observations.values.first { $0.pid == pid }?.onChange(.content)
    }

    func emitChange(pid: pid_t, generation: UInt64) {
        registrationHistory.first { $0.pid == pid && $0.generation == generation }?.onChange(.content)
    }

    // MARK: - Private

    private struct Observation {
        let pid: pid_t
        let generation: UInt64
        let onChange: @Sendable (AccessibilityChange) -> Void
    }

    private var observations: [UUID: Observation] = [:]
    private var registrationHistory: [Observation] = []
    private var stops = 0
    private var registrationAttempts = 0
    private let statuses: [AccessibilityObservationStatus]
}

// MARK: - TestSecureFocusClock

private final class TestSecureFocusClock: SecureFocusClock, Sendable {
    // MARK: - Internal

    var pendingSleepCount: Int {
        state.withLock { $0.sleepers.count }
    }

    var pendingSleepDurations: [Duration] {
        state.withLock { state in
            state.sleepers.map { state.now.duration(to: $0.deadline) }
        }
    }

    func now() -> ContinuousClock.Instant {
        state.withLock(\.now)
    }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        let deadline = now().advanced(by: duration)
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let cancelled = state.withLock { state in
                    guard !Task.isCancelled else {
                        return true
                    }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return false
                }
                if cancelled {
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, any Error>? = state.withLock { state in
                guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else {
                    return nil
                }
                return state.sleepers.remove(at: index).continuation
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func advance(by duration: Duration) {
        let continuations = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let ready = state.sleepers.filter { $0.deadline <= state.now }
            state.sleepers.removeAll { $0.deadline <= state.now }
            return ready.map(\.continuation)
        }
        continuations.forEach { $0.resume() }
    }

    // MARK: - Private

    private struct Sleeper {
        let id: UUID
        let deadline: ContinuousClock.Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = ContinuousClock().now
        var sleepers: [Sleeper] = []
    }

    private let state = Mutex(State())
}

// MARK: - Eventually

private func eventually(
    attempts: Int = 100,
    _ condition: @escaping () async -> Bool
)
    async throws {
    for _ in 0..<attempts {
        if await condition() {
            return
        }
        await Task.yield()
    }
    XCTFail("Condition did not become true")
}
