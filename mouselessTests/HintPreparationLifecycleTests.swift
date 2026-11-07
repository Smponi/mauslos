import ApplicationServices
import CoreGraphics
@testable import mouseless
import Synchronization
import XCTest

// MARK: - HintPreparationLifecycleTests

final class HintPreparationLifecycleTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testContentNotificationKeepsVisibleHintsSelectable() async {
        let scanner = makeScanner()
        let observer = PreparationTestObserver()
        let preparation = HintPreparationController(
            access: scanner, workspace: PreparationTestWorkspace(), settings: MockSettings(),
            observer: observer, monitor: PreparationTestMonitor(), delay: .zero
        )
        let controller = HintModeController(
            access: scanner, workspace: PreparationTestWorkspace(), preparation: preparation
        )
        let delegate = PreparationSelectionDelegate()
        controller.delegate = delegate
        controller.startPreparation()
        await controller.drain()
        controller.activate()
        await controller.drain()
        XCTAssertTrue(controller.isActive)

        for notification in [
            kAXValueChangedNotification,
            kAXLayoutChangedNotification,
            kAXFocusedUIElementChangedNotification,
            kAXSelectedChildrenChangedNotification,
            kAXUIElementDestroyedNotification,
        ] {
            await observer.emit(notification: notification as CFString)
            await Task.yield()
            await controller.drain()
            XCTAssertTrue(controller.isActive)
            XCTAssertEqual(delegate.cancelCount, 0)
        }
        XCTAssertTrue(controller.handleChar("a"))
        await controller.drain()
        XCTAssertEqual(delegate.selectionCount, 1)
        controller.stopPreparation()
        await controller.drain()
    }

    @MainActor
    func testWindowChangeStillCancelsVisibleHints() async {
        let scanner = makeScanner()
        let observer = PreparationTestObserver()
        let preparation = HintPreparationController(
            access: scanner, workspace: PreparationTestWorkspace(), settings: MockSettings(),
            observer: observer, monitor: PreparationTestMonitor(), delay: .zero
        )
        let controller = HintModeController(
            access: scanner, workspace: PreparationTestWorkspace(), preparation: preparation
        )
        let delegate = PreparationSelectionDelegate()
        controller.delegate = delegate
        controller.startPreparation()
        await controller.drain()
        controller.activate()
        await controller.drain()
        await observer.emit(notification: kAXFocusedWindowChangedNotification as CFString)
        XCTAssertFalse(preparation.activationIsCurrent)
        await Task.yield()
        await controller.drain()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(delegate.cancelCount, 1)
        controller.stopPreparation()
        await controller.drain()
    }

    @MainActor
    func testContentChangeDuringSelectionPreservesFreshValidation() async {
        let access = PreparationValidationAccess()
        let preparation = makePreparation(access, monitor: PreparationTestMonitor())
        let controller = HintModeController(
            access: access, workspace: PreparationTestWorkspace(), preparation: preparation
        )
        let delegate = PreparationSelectionDelegate()
        controller.delegate = delegate
        controller.activate()
        await controller.drain()
        XCTAssertTrue(controller.handleChar("a"))
        await access.waitUntilValidation()
        preparation.invalidate(.content)
        XCTAssertTrue(preparation.activationIsCurrent)
        await access.finishValidation()
        await controller.drain()
        XCTAssertEqual(delegate.selectionCount, 1)
        XCTAssertEqual(delegate.cancelCount, 0)
        controller.stopPreparation()
        await controller.drain()
    }

    @MainActor
    func testInputRevokesPreparedActivationAndResumeRebuildsIt() async throws {
        let scanner = makeScanner()
        let monitor = PreparationTestMonitor()
        let controller = makePreparation(scanner, monitor: monitor)
        controller.start()
        await controller.drain()
        let oldTicket = try XCTUnwrap(controller.ticket)
        controller.pause()
        XCTAssertTrue(controller.activationIsCurrent)
        monitor.change?()
        XCTAssertFalse(controller.activationIsCurrent)
        XCTAssertNil(controller.ticket)
        controller.resume()
        await controller.drain()
        XCTAssertNotEqual(controller.ticket?.token, oldTicket.token)
        controller.stop()
        await controller.drain()
        XCTAssertNil(controller.ticket)
        XCTAssertNil(monitor.change)
    }

    @MainActor
    func testThousandInvalidationsAndScrollEventsScheduleOnePreparation() async {
        // Virtual time: every sleep advances the clock by exactly what was asked.
        let clock = PreparationVirtualClock()
        let activity = PreparationActivity { clock.now }
        let controller = HintPreparationController(
            access: makeScanner(), workspace: PreparationTestWorkspace(), settings: MockSettings(),
            observer: PreparationTestObserver(), monitor: PreparationTestMonitor(), delay: .milliseconds(250),
            activity: activity
        ) { clock.advance(by: $0) }
        var publications = 0
        controller.onPrepared = { _ in publications += 1 }
        controller.start()
        for _ in 0..<1000 {
            controller.invalidate()
            _ = activity.record()
        }
        await controller.drain()

        XCTAssertEqual(controller.scheduledPreparationCount, 1)
        XCTAssertEqual(publications, 1)
        XCTAssertGreaterThanOrEqual(clock.now, 250_000_000, "prepared only after the quiet period")
        controller.stop()
        await controller.drain()
    }

    func testActivityOpensOneBurstUntilQuiet() {
        let clock = PreparationVirtualClock()
        let activity = PreparationActivity { clock.now }
        XCTAssertTrue(activity.record())
        XCTAssertFalse(activity.record())
        XCTAssertFalse(activity.settleIfQuiet(quietPeriod: 250, at: clock.now + 100))
        XCTAssertTrue(activity.settleIfQuiet(quietPeriod: 250, at: clock.now + 250))
        XCTAssertTrue(activity.record(), "a new burst revokes again")
        activity.endBurst()
        XCTAssertTrue(activity.record(), "hint activation ends the burst")
    }

    @MainActor
    func testStopWaitsForBlockedPreparationAndCannotPublishLateTicket() async {
        let gate = BlockingAXGate()
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXWindow"))
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, blockedNodeID: 0, blockingGate: gate),
            clock: ContinuousScanClock()
        )
        let controller = makePreparation(scanner, monitor: PreparationTestMonitor())
        var publications = 0
        controller.onPrepared = { _ in publications += 1 }
        controller.start()
        await gate.waitUntilStarted()
        controller.stop()
        var drained = false
        let draining = Task { @MainActor in await controller.drain()
            drained = true
        }
        await Task.yield()
        XCTAssertFalse(drained)
        gate.unblock()
        await draining.value
        XCTAssertTrue(drained)
        XCTAssertEqual(publications, 0)
        XCTAssertNil(controller.ticket)
    }

    @MainActor
    func testUnavailableObservationUsesFreshActivation() async {
        let scanner = makeScanner()
        let settings = MockSettings()
        let preparation = HintPreparationController(
            access: scanner, workspace: PreparationTestWorkspace(), settings: settings,
            observer: PreparationTestObserver(status: .unavailable), monitor: PreparationTestMonitor(), delay: .zero
        )
        preparation.start()
        await preparation.drain()
        XCTAssertNil(preparation.ticket)
        let controller = HintModeController(
            settings: settings,
            access: scanner,
            workspace: PreparationTestWorkspace(),
            preparation: preparation
        )
        controller.activate()
        await controller.drain()
        XCTAssertNotNil(controller.lastActivationDuration)
        XCTAssertFalse(preparation.lastActivationUsedPreparation)
        controller.deactivate()
        controller.stopPreparation()
        await controller.drain()
    }

    @MainActor
    func testInvalidationDuringSelectionCancelsOnceAndDrainsValidation() async {
        let access = PreparationValidationAccess()
        let preparation = makePreparation(access, monitor: PreparationTestMonitor())
        let controller = HintModeController(
            access: access,
            workspace: PreparationTestWorkspace(),
            preparation: preparation
        )
        let delegate = PreparationSelectionDelegate()
        controller.delegate = delegate
        controller.activate()
        await controller.drain()
        XCTAssertTrue(controller.handleChar("a"))
        await access.waitUntilValidation()
        preparation.invalidate()
        XCTAssertEqual(delegate.cancelCount, 1)
        await access.finishValidation()
        await controller.drain()
        XCTAssertEqual(delegate.selectionCount, 0)
        controller.stopPreparation()
        await controller.drain()
    }

    @MainActor
    func testAppKitSubmissionMeasurements() async throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_PERFORMANCE_AUDIT"] == "1" else {
            throw XCTSkip("Opt-in fixture scan through native AppKit submission; excludes real AX IPC and compositor")
        }
        let scanner = makeScanner(nodeCount: 5000, buttonCount: 100)
        let settings = MockSettings()
        let workspace = PreparationTestWorkspace()
        let preparation = makePreparation(scanner, monitor: PreparationTestMonitor())
        let warm = HintModeController(
            settings: settings,
            access: scanner,
            workspace: workspace,
            preparation: preparation
        )
        warm.startPreparation()
        await warm.drain()
        var coldValues: [Double] = []
        var warmValues: [Double] = []
        for sample in 0...30 {
            let cold = HintModeController(settings: settings, access: scanner, workspace: workspace)
            cold.activate()
            await cold.drain()
            let coldDuration = try XCTUnwrap(cold.lastActivationDuration)
            cold.deactivate()
            cold.stopPreparation()
            warm.activate()
            await warm.drain()
            let warmDuration = try XCTUnwrap(warm.lastActivationDuration)
            XCTAssertTrue(preparation.lastActivationUsedPreparation)
            if sample > 0 {
                coldValues.append(milliseconds(coldDuration))
                warmValues.append(milliseconds(warmDuration))
            }
            warm.deactivate()
            await warm.drain()
        }
        warm.stopPreparation()
        await warm.drain()
        let attachment = XCTAttachment(string: "cold_appkit_ms=\(coldValues)\nwarm_appkit_ms=\(warmValues)")
        attachment.name = "Hint AppKit submission"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Private

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    @MainActor
    private func makePreparation(
        _ scanner: any AccessibilityAccessing,
        monitor: PreparationTestMonitor
    )
        -> HintPreparationController {
        HintPreparationController(
            access: scanner,
            workspace: PreparationTestWorkspace(),
            settings: MockSettings(),
            observer: PreparationTestObserver(),
            monitor: monitor,
            delay: .zero
        )
    }

    private func makeScanner(
        nodeCount: Int = 1,
        buttonCount: Int = 1
    )
        -> AccessibilityScanner<FixtureAXTransport, ContinuousScanClock> {
        let children = (1...nodeCount).map { index in
            FixtureAXNode(id: index, snapshot: index <= buttonCount ? AXNodeSnapshot(
                role: "AXButton", frame: CGRect(x: index % 20 * 45, y: index / 20 * 50, width: 30, height: 30),
                label: "Button \(index)"
            ) : AXNodeSnapshot(role: "AXGroup"))
        }
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXWindow", children: children))
        return AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
    }
}

// MARK: - PreparationTestMonitor

@MainActor
private final class PreparationTestMonitor: HintPreparationMonitoring {
    var change: (@MainActor () -> Void)?

    func start(onChange: @escaping @MainActor () -> Void) {
        change = onChange
    }

    func stop() {
        change = nil
    }
}

// MARK: - PreparationTestWorkspace

@MainActor
private struct PreparationTestWorkspace: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.preparation")
    }
}

// MARK: - PreparationTestObserver

private actor PreparationTestObserver: AccessibilityChangeObserving {
    // MARK: - Lifecycle

    init(status: AccessibilityObservationStatus = .active) {
        self.status = status
    }

    // MARK: - Internal

    func watch(
        token _: UUID,
        pid _: pid_t,
        generation _: UInt64,
        kind _: AccessibilityObservationKind,
        onChange: @escaping @Sendable (AccessibilityChange) -> Void
    )
        -> AccessibilityObservationStatus {
        callback = onChange
        return status
    }

    func stop(token _: UUID, generation _: UInt64) {}

    func emit(notification: CFString) {
        callback?(AccessibilityChange(notification: notification))
    }

    // MARK: - Private

    private let status: AccessibilityObservationStatus
    private var callback: (@Sendable (AccessibilityChange) -> Void)?
}

// MARK: - PreparationSelectionDelegate

@MainActor
private final class PreparationSelectionDelegate: HintModeDelegate {
    var cancelCount = 0
    var selectionCount = 0

    func hintModeDidMoveCursor(to _: GlobalPoint) {}
    func hintModeDidSelectElement(at _: GlobalPoint) {
        selectionCount += 1
    }

    func hintModeDidCancel() {
        cancelCount += 1
    }
}

// MARK: - PreparationValidationAccess

private actor PreparationValidationAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) -> ScanSnapshot {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let target = TargetSnapshot(
            id: UUID(), identity: TargetIdentity(
                pid: request.pid,
                role: "AXButton",
                subrole: "",
                accessibilityIdentifier: "fixture",
                expectedFrame: frame,
                menuPath: []
            ),
            kind: .clickable, frame: frame, hint: "a", label: "Fixture", role: "AXButton", breadcrumb: [],
            shortcut: nil, isTextElement: false
        )
        return ScanSnapshot(pid: request.pid, generation: request.generation, targets: [target], metrics: ScanMetrics(
            totalDurationNanoseconds: 0,
            firstUsefulResultNanoseconds: nil,
            visitedNodes: 1,
            axCalls: 0,
            axBatchCalls: 0,
            axRequestedAttributes: 0,
            resultCount: 1,
            mainThreadAXCalls: 0
        ))
    }

    func perform(_: TargetOperationRequest) async -> TargetOperationResult {
        await withCheckedContinuation { continuation in
            pending = continuation
            ready?.resume()
            ready = nil
        }
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    func waitUntilValidation() async {
        if pending == nil {
            await withCheckedContinuation { ready = $0 }
        }
    }

    func finishValidation() {
        pending?.resume(returning: .valid(frame: CGRect(x: 20, y: 20, width: 80, height: 30)))
        pending = nil
    }

    // MARK: - Private

    private var pending: CheckedContinuation<TargetOperationResult, Never>?
    private var ready: CheckedContinuation<Void, Never>?
}

// MARK: - PreparationVirtualClock

private final class PreparationVirtualClock: Sendable {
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
