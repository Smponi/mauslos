import ApplicationServices
import CoreGraphics
@testable import mouseless
import Synchronization
import XCTest

// MARK: - HintPreparationCoalescingTests

/// AX notification floods: every notification revokes synchronously (epochs), but content costs one main hop per
/// burst and context one hop per main turn. The fake observer calls the real callback directly and synchronously,
/// so "before main runs" is exactly the code between two awaits. Virtual time; no real AX, focus or timing.
@MainActor
final class HintPreparationCoalescingTests: XCTestCase {
    func testContentFloodRevokesEveryTimeButReachesMainOnce() async throws {
        let fixture = await CoalescingFixture.prepared()
        let revision = fixture.controller.revision
        let scheduled = fixture.controller.scheduledPreparationCount
        let oldTicket = try XCTUnwrap(fixture.controller.ticket)

        for _ in 0..<100 {
            fixture.observer.emit(kAXValueChangedNotification)
        }
        XCTAssertEqual(fixture.controller.revision, revision + 100, "each notification revokes at once")
        XCTAssertTrue(fixture.invalidations.isEmpty, "no main hop yet")

        await fixture.settle()
        XCTAssertEqual(fixture.invalidations, [.content], "one hop for the burst")
        XCTAssertEqual(fixture.controller.scheduledPreparationCount, scheduled + 1)
        XCTAssertNotEqual(fixture.controller.ticket?.token, oldTicket.token, "prepared again after the quiet period")
        await fixture.stop()
    }

    func testSwallowedContentKeepsMovingTheQuietDeadline() async {
        let fixture = await CoalescingFixture.prepared()
        var preparedAt: UInt64 = 0
        fixture.controller.onPrepared = { [clock = fixture.clock] _ in preparedAt = clock.now }
        // The first quiet wait sleeps 200 ms, then a content notification lands inside the open burst.
        let lateNotificationAt = fixture.clock.now + 200_000_000
        fixture.sleeps.push { [clock = fixture.clock, observer = fixture.observer] _ in
            clock.advance(by: .milliseconds(200))
            observer.emit(kAXLayoutChangedNotification)
        }
        fixture.observer.emit(kAXValueChangedNotification)

        await fixture.settle()
        XCTAssertEqual(fixture.invalidations, [.content], "the late notification was swallowed")
        XCTAssertGreaterThanOrEqual(preparedAt, lateNotificationAt + 250_000_000, "250 ms after the last one")
        XCTAssertEqual(fixture.sleeps.requested.last, .milliseconds(250), "the deadline moved by a full period")
        await fixture.stop()
    }

    func testContentDuringActiveInteractionKeepsItAndNeverSwallowsTheNextInputRevocation() async {
        let fixture = await CoalescingFixture.prepared()
        let hints = HintModeController(
            access: fixture.access, workspace: CoalescingWorkspace(), preparation: fixture.controller
        )
        let delegate = CoalescingSelectionDelegate()
        hints.delegate = delegate
        fixture.observeInvalidations()
        hints.activate()
        await hints.drain()
        XCTAssertTrue(hints.isActive)

        for _ in 0..<10 {
            fixture.observer.emit(kAXValueChangedNotification)
        }
        await fixture.runMainUntilDelivered()
        await hints.drain()
        XCTAssertTrue(hints.isActive, "content leaves visible hints intact")
        XCTAssertEqual(delegate.cancelCount, 0)

        // The content burst is not the input burst `pause()` ended: the next click or passed key still revokes.
        XCTAssertTrue(fixture.controller.activity.record(), "first user input opens a burst")
        hints.invalidatePreparation()
        XCTAssertEqual(delegate.cancelCount, 1)
        XCTAssertFalse(hints.isActive)
        await hints.drain()
        await fixture.stop()
    }

    func testContextFloodBeforeAMainTurnRevokesAtOnceAndCostsOneHop() async {
        let fixture = await CoalescingFixture.prepared()
        fixture.controller.pause()
        XCTAssertTrue(fixture.controller.activationIsCurrent)

        for _ in 0..<5 {
            fixture.observer.emit(kAXFocusedWindowChangedNotification)
        }
        XCTAssertFalse(fixture.controller.activationIsCurrent, "interaction revoked before main runs")
        XCTAssertTrue(fixture.invalidations.isEmpty)

        await fixture.runMainUntilDelivered()
        XCTAssertEqual(fixture.invalidations, [.context])

        // A later main turn: every context notification reaches main again.
        fixture.observer.emit(kAXWindowMovedNotification)
        await fixture.runMainUntilDelivered(count: 2)
        XCTAssertEqual(fixture.invalidations, [.context, .context])
        await fixture.stop()
    }

    func testContextCancelsAnActiveInteractionOnce() async {
        let fixture = await CoalescingFixture.prepared()
        let hints = HintModeController(
            access: fixture.access, workspace: CoalescingWorkspace(), preparation: fixture.controller
        )
        let delegate = CoalescingSelectionDelegate()
        hints.delegate = delegate
        hints.activate()
        await hints.drain()
        XCTAssertTrue(hints.isActive)

        fixture.observer.emit(kAXWindowResizedNotification)
        fixture.observer.emit(kAXMenuOpenedNotification)
        fixture.observer.emit(kAXFocusedWindowChangedNotification)
        for _ in 0..<100 where hints.isActive {
            await Task.yield()
        }
        await hints.drain()
        XCTAssertFalse(hints.isActive)
        XCTAssertEqual(delegate.cancelCount, 1)
        await fixture.stop()
    }

    func testMixedContentAndContextBeforeAMainTurnDeliverContext() async {
        let fixture = await CoalescingFixture.prepared()
        fixture.observer.emit(kAXValueChangedNotification)
        fixture.observer.emit(kAXWindowMovedNotification)
        fixture.observer.emit(kAXValueChangedNotification)
        await fixture.runMainUntilDelivered()
        XCTAssertEqual(fixture.invalidations, [.context], "a pending content hop carries the context change")
        await fixture.settle()

        fixture.observer.emit(kAXWindowCreatedNotification)
        fixture.observer.emit(kAXLayoutChangedNotification)
        await fixture.runMainUntilDelivered(count: 2)
        XCTAssertEqual(fixture.invalidations, [.context, .context])
        await fixture.stop()
    }

    func testNotificationDuringPrepareDiscardsItAndSchedulesAgain() async {
        let fixture = await CoalescingFixture.prepared()
        fixture.access.holdNextPreparation()
        fixture.controller.invalidate(.content)
        await fixture.access.waitUntilHeld()
        let scheduled = fixture.controller.scheduledPreparationCount
        fixture.invalidations.removeAll()
        var publications = 0
        fixture.controller.onPrepared = { _ in publications += 1 }

        // Quiet wait is over (both bursts settled); this notification opens a new content burst.
        fixture.observer.emit(kAXValueChangedNotification)
        await fixture.runMainUntilDelivered()
        XCTAssertEqual(fixture.controller.scheduledPreparationCount, scheduled + 1, "a new preparation")

        fixture.access.releaseHeld()
        await fixture.controller.drain()
        XCTAssertEqual(publications, 1, "only the new preparation publishes")
        let stale = fixture.access.heldToken
        let discarded = fixture.access.discarded
        XCTAssertTrue(stale.map(discarded.contains) ?? false, "the stale preparation was discarded")
        XCTAssertNotNil(fixture.controller.ticket)
        XCTAssertNotEqual(fixture.controller.ticket?.token, stale)
        await fixture.stop()
    }

    func testHintModeTurnedOffDuringTheQuietWaitPreparesNothing() async {
        let fixture = await CoalescingFixture.prepared()
        var publications = 0
        fixture.controller.onPrepared = { _ in publications += 1 }
        fixture.controller.invalidate(.content)
        fixture.settings.hintModeEnabled = false
        await fixture.controller.drain()

        XCTAssertEqual(publications, 0)
        XCTAssertNil(fixture.controller.ticket)
        await fixture.stop()
    }
}

// MARK: - CoalescingFixture

@MainActor
private final class CoalescingFixture {
    // MARK: - Lifecycle

    private init() {
        let clock = CoalescingClock()
        let sleeps = ScriptedSleep(clock: clock)
        self.clock = clock
        self.sleeps = sleeps
        controller = HintPreparationController(
            access: access, workspace: CoalescingWorkspace(), settings: settings, observer: observer,
            monitor: CoalescingMonitor(), delay: .milliseconds(250), activity: PreparationActivity { clock.now }
        ) { await sleeps.sleep($0) }
        observeInvalidations()
    }

    // MARK: - Internal

    let clock: CoalescingClock
    let sleeps: ScriptedSleep
    let access = GatedPreparationAccess()
    let settings = MockSettings()
    let observer = CoalescingObserver()
    let controller: HintPreparationController
    var invalidations: [AccessibilityChange] = []

    /// Started, first preparation published (the observer is registered), invalidations reset.
    static func prepared() async -> CoalescingFixture {
        let fixture = CoalescingFixture()
        fixture.controller.start()
        await fixture.controller.drain()
        fixture.invalidations.removeAll()
        return fixture
    }

    /// (Re)installs the recording hook, keeping whatever `HintModeController` installed.
    func observeInvalidations() {
        let previous = controller.onInvalidated
        controller.onInvalidated = { [weak self] change in
            self?.invalidations.append(change)
            previous?(change)
        }
    }

    func runMainUntilDelivered(count: Int = 1) async {
        for _ in 0..<1000 where invalidations.count < count {
            await Task.yield()
        }
    }

    func settle() async {
        await runMainUntilDelivered()
        await controller.drain()
    }

    func stop() async {
        controller.stop()
        await controller.drain()
    }
}

// MARK: - CoalescingObserver

/// Calls the controller's real `@Sendable` callback synchronously from whichever thread emits.
private final class CoalescingObserver: AccessibilityChangeObserving {
    // MARK: - Internal

    func watch(
        token _: UUID,
        pid _: pid_t,
        generation _: UInt64,
        kind _: AccessibilityObservationKind,
        onChange: @escaping @Sendable (AccessibilityChange) -> Void
    )
        async -> AccessibilityObservationStatus {
        callback.withLock { $0 = onChange }
        return .active
    }

    func stop(token _: UUID, generation _: UInt64) async {}

    func emit(_ notification: String) {
        let onChange = callback.withLock { $0 }
        onChange?(AccessibilityChange(notification: notification as CFString))
    }

    // MARK: - Private

    private let callback = Mutex<(@Sendable (AccessibilityChange) -> Void)?>(nil)
}

// MARK: - GatedPreparationAccess

private let gatedFrame = CGRect(x: 20, y: 20, width: 80, height: 30)

// MARK: - GatedPreparationAccess

/// Prepares instantly, except one preparation the test holds until it releases it.
private final class GatedPreparationAccess: AccessibilityAccessing {
    // MARK: - Internal

    var discarded: Set<UUID> {
        state.withLock { $0.discarded }
    }

    /// Token of the preparation the test held (published after `releaseHeld`).
    var heldToken: UUID? {
        state.withLock { $0.heldToken }
    }

    func holdNextPreparation() {
        state.withLock { $0.holdsNext = true }
    }

    func waitUntilHeld() async {
        await withCheckedContinuation { continuation in
            let isHeld = state.withLock { state in
                if state.held == nil {
                    state.heldReady = continuation
                }
                return state.held != nil
            }
            if isHeld {
                continuation.resume()
            }
        }
    }

    func releaseHeld() {
        let held = state.withLock { state in
            defer { state.held = nil }
            return state.held
        }
        held?.resume()
    }

    func prepareHints(_ request: ScanRequest) async throws -> PreparedHintScan? {
        let token = UUID()
        let holds = state.withLock { state in
            defer { state.holdsNext = false }
            return state.holdsNext
        }
        if holds {
            await withCheckedContinuation { continuation in
                let ready = state.withLock { state in
                    state.heldToken = token
                    state.held = continuation
                    defer { state.heldReady = nil }
                    return state.heldReady
                }
                ready?.resume()
            }
        }
        return PreparedHintScan(token: token, preview: snapshot(request))
    }

    func refreshHints(_ request: ScanRequest, preparation _: UUID) async throws -> ScanSnapshot? {
        snapshot(request)
    }

    func discardPreparedHints(_ token: UUID) async {
        state.withLock { _ = $0.discarded.insert(token) }
    }

    func scan(_ request: ScanRequest) async throws -> ScanSnapshot {
        snapshot(request)
    }

    func perform(_: TargetOperationRequest) async -> TargetOperationResult {
        .valid(frame: gatedFrame)
    }

    func focusedRole(for _: pid_t) async -> String? {
        nil
    }

    // MARK: - Private

    private struct State {
        var discarded: Set<UUID> = []
        var heldToken: UUID?
        var holdsNext = false
        var held: CheckedContinuation<Void, Never>?
        var heldReady: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())

    private func snapshot(_ request: ScanRequest) -> ScanSnapshot {
        let target = TargetSnapshot(
            id: UUID(), identity: TargetIdentity(
                pid: request.pid, role: "AXButton", subrole: "", accessibilityIdentifier: "fixture",
                expectedFrame: gatedFrame, menuPath: []
            ),
            kind: .clickable, frame: gatedFrame, hint: "a", label: "Fixture", role: "AXButton", breadcrumb: [],
            shortcut: nil, isTextElement: false
        )
        return ScanSnapshot(pid: request.pid, generation: request.generation, targets: [target], metrics: ScanMetrics(
            totalDurationNanoseconds: 0, firstUsefulResultNanoseconds: nil, visitedNodes: 1, axCalls: 0,
            axBatchCalls: 0, axRequestedAttributes: 0, resultCount: 1, mainThreadAXCalls: 0
        ))
    }
}

// MARK: - ScriptedSleep

/// Virtual sleep: advances the clock by what was asked, or runs the next scripted step instead.
private final class ScriptedSleep: Sendable {
    // MARK: - Lifecycle

    init(clock: CoalescingClock) {
        self.clock = clock
    }

    // MARK: - Internal

    var requested: [Duration] {
        state.withLock { $0.requested }
    }

    func push(_ step: @escaping @Sendable (Duration) -> Void) {
        state.withLock { $0.steps.append(step) }
    }

    func sleep(_ duration: Duration) async {
        let step = state.withLock { state -> (@Sendable (Duration) -> Void)? in
            state.requested.append(duration)
            return state.steps.isEmpty ? nil : state.steps.removeFirst()
        }
        if let step {
            step(duration)
        } else {
            clock.advance(by: duration)
        }
    }

    // MARK: - Private

    private struct State {
        var requested: [Duration] = []
        var steps: [@Sendable (Duration) -> Void] = []
    }

    private let clock: CoalescingClock
    private let state = Mutex(State())
}

// MARK: - CoalescingClock

private final class CoalescingClock: Sendable {
    // MARK: - Internal

    var now: UInt64 {
        storage.withLock { $0 }
    }

    func advance(by duration: Duration) {
        let components = duration.components
        let nanoseconds = UInt64(components.seconds) * 1_000_000_000 + UInt64(components.attoseconds / 1_000_000_000)
        storage.withLock { $0 += max(nanoseconds, 1) }
    }

    // MARK: - Private

    private let storage = Mutex<UInt64>(1)
}

// MARK: - CoalescingMonitor

@MainActor
private final class CoalescingMonitor: HintPreparationMonitoring {
    func start(onChange _: @escaping @MainActor () -> Void) {}
    func stop() {}
}

// MARK: - CoalescingWorkspace

@MainActor
private struct CoalescingWorkspace: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.coalescing")
    }
}

// MARK: - CoalescingSelectionDelegate

@MainActor
private final class CoalescingSelectionDelegate: HintModeDelegate {
    var cancelCount = 0

    func hintModeDidMoveCursor(to _: GlobalPoint) {}
    func hintModeDidSelectElement(at _: GlobalPoint) {}
    func hintModeDidCancel() {
        cancelCount += 1
    }
}
