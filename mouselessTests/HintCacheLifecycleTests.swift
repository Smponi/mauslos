@testable import mouseless
import XCTest

// MARK: - HintCacheLifecycleTests

final class HintCacheLifecycleTests: XCTestCase {
    @MainActor
    func testStopRemovesObserversCancelsScanAndBlocksLateReactivation() async {
        let access = ControlledCacheAccess()
        let activationObserver = RecordingWorkspaceActivationObserver()
        let changeObserver = RecordingAccessibilityChangeObserver()
        let manager = HintCacheManager(
            access: access,
            workspace: CacheWorkspace(pid: 41),
            activationObserver: activationObserver,
            uiWatcher: UIChangeWatcher(observer: changeObserver)
        )

        manager.startWatching()
        await access.waitUntilScanStarted(count: 1)
        await changeObserver.waitUntilWatching()

        XCTAssertTrue(manager.isWatching)
        XCTAssertEqual(activationObserver.startCount, 1)

        manager.stopWatching()
        activationObserver.send(RunningApplicationSnapshot(pid: 99, bundleIdentifier: "late.app"))
        await access.completeAll()
        await manager.drain()

        XCTAssertFalse(manager.isWatching)
        XCTAssertEqual(activationObserver.stopCount, 1)
        let stopCount = await changeObserver.stopCount()
        XCTAssertEqual(stopCount, 1)
        let scanCount = await access.scanCount()
        XCTAssertEqual(scanCount, 1)
        XCTAssertTrue(manager.getCachedElements(for: 41).isEmpty)
    }

    @MainActor
    func testReenableCreatesOneFreshObserverAndScanSet() async {
        let access = ControlledCacheAccess()
        let activationObserver = RecordingWorkspaceActivationObserver()
        let changeObserver = RecordingAccessibilityChangeObserver()
        let manager = HintCacheManager(
            access: access,
            workspace: CacheWorkspace(pid: 52),
            activationObserver: activationObserver,
            uiWatcher: UIChangeWatcher(observer: changeObserver)
        )

        manager.startWatching()
        await access.waitUntilScanStarted(count: 1)
        manager.stopWatching()
        await access.completeAll()
        await manager.drain()

        manager.startWatching()
        await access.waitUntilScanStarted(count: 2)

        XCTAssertEqual(activationObserver.startCount, 2)
        XCTAssertEqual(activationObserver.stopCount, 1)
        let scanCount = await access.scanCount()
        XCTAssertEqual(scanCount, 2)

        manager.stopWatching()
        await access.completeAll()
        await manager.drain()
    }
}

// MARK: - CacheWorkspace

@MainActor
private struct CacheWorkspace: WorkspaceApplicationProviding {
    let pid: pid_t

    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: pid, bundleIdentifier: "cache.test")
    }
}

// MARK: - RecordingWorkspaceActivationObserver

@MainActor
private final class RecordingWorkspaceActivationObserver: WorkspaceActivationObserving {
    // MARK: - Internal

    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start(onActivation: @escaping @MainActor (RunningApplicationSnapshot) -> Void) {
        startCount += 1
        callback = onActivation
    }

    func stop() {
        stopCount += 1
        callback = nil
    }

    func send(_ application: RunningApplicationSnapshot) {
        callback?(application)
    }

    // MARK: - Private

    private var callback: (@MainActor (RunningApplicationSnapshot) -> Void)?
}

// MARK: - RecordingAccessibilityChangeObserver

private actor RecordingAccessibilityChangeObserver: AccessibilityChangeObserving {
    // MARK: - Internal

    func watch(
        token _: UUID,
        pid _: pid_t,
        generation _: UInt64,
        kind _: AccessibilityObservationKind,
        onChange _: @escaping @Sendable () -> Void
    )
        async -> AccessibilityObservationStatus {
        watches += 1
        watchWaiters.forEach { $0.resume() }
        watchWaiters = []
        return .active
    }

    func stop(token _: UUID, generation _: UInt64) async {
        stops += 1
    }

    func waitUntilWatching() async {
        guard watches == 0 else {
            return
        }
        await withCheckedContinuation { continuation in
            watchWaiters.append(continuation)
        }
    }

    func stopCount() -> Int {
        stops
    }

    // MARK: - Private

    private var watches = 0
    private var stops = 0
    private var watchWaiters: [CheckedContinuation<Void, Never>] = []
}

// MARK: - ControlledCacheAccess

private actor ControlledCacheAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) async throws -> ScanSnapshot {
        requests += 1
        requestWaiters.forEach { $0.resume() }
        requestWaiters = []
        return await withCheckedContinuation { continuation in
            scanContinuations.append((request, continuation))
        }
    }

    func perform(_: TargetOperationRequest) async -> TargetOperationResult {
        .unsupported
    }

    func focusedRole(for _: pid_t) async -> String? {
        nil
    }

    func waitUntilScanStarted(count: Int) async {
        while requests < count {
            await withCheckedContinuation { continuation in
                requestWaiters.append(continuation)
            }
        }
    }

    func completeAll() {
        let pending = scanContinuations
        scanContinuations = []
        for (request, continuation) in pending {
            continuation.resume(returning: ScanSnapshot(
                pid: request.pid,
                generation: request.generation,
                targets: [],
                metrics: .empty
            ))
        }
    }

    func scanCount() -> Int {
        requests
    }

    // MARK: - Private

    private var requests = 0
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []
    private var scanContinuations: [(ScanRequest, CheckedContinuation<ScanSnapshot, Never>)] = []
}

extension ScanMetrics {
    fileprivate static let empty = ScanMetrics(
        totalDurationNanoseconds: 0,
        firstUsefulResultNanoseconds: nil,
        visitedNodes: 0,
        axCalls: 0,
        axBatchCalls: 0,
        axRequestedAttributes: 0,
        resultCount: 0,
        mainThreadAXCalls: 0
    )
}
