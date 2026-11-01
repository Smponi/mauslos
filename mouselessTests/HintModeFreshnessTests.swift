@testable import mouseless
import XCTest

// MARK: - HintModeFreshnessTests

final class HintModeFreshnessTests: XCTestCase {
    @MainActor
    func testActivationWaitsForFreshScanBeforeAcceptingHints() async {
        let access = SuspendedHintAccess()
        let controller = HintModeController(
            access: access,
            workspace: HintWorkspace(pid: 31)
        )

        controller.activate()
        await access.waitUntilScanStarted()

        XCTAssertTrue(controller.isActive)
        XCTAssertFalse(controller.handleChar("a"))

        controller.deactivate()
        await access.completeScan()
        await controller.drain()
    }

    @MainActor
    func testEmptyScanShowsAnnouncedFeedbackAndCancels() async {
        let access = SuspendedHintAccess()
        let feedback = RecordingFeedback()
        let controller = HintModeController(
            access: access,
            workspace: HintWorkspace(pid: 32),
            feedback: feedback
        )

        controller.activate()
        await access.waitUntilScanStarted()
        await access.completeScan()
        await controller.drain()

        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(feedback.presented.map(\.title), [HintFeedback.noTargets(gridKey: nil).title])
    }

    @MainActor
    func testScanFailureShowsFeedback() async {
        let feedback = RecordingFeedback()
        let controller = HintModeController(
            access: FailingHintAccess(),
            workspace: HintWorkspace(pid: 33),
            feedback: feedback
        )

        controller.activate()
        await controller.drain()

        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(feedback.presented.map(\.title), [HintFeedback.scanFailed(gridKey: nil).title])
    }
}

// MARK: - RecordingFeedback

@MainActor
private final class RecordingFeedback: UserFeedbackPresenting {
    private(set) var presented: [UserFeedback] = []

    func present(_ feedback: UserFeedback) {
        presented.append(feedback)
    }

    func dismiss() {}
}

// MARK: - FailingHintAccess

private actor FailingHintAccess: AccessibilityAccessing {
    struct ScanError: Error {}

    func scan(_: ScanRequest) async throws -> ScanSnapshot {
        throw ScanError()
    }

    func perform(_: TargetOperationRequest) async -> TargetOperationResult {
        .unsupported
    }

    func focusedRole(for _: pid_t) async -> String? {
        nil
    }
}

// MARK: - HintWorkspace

@MainActor
private struct HintWorkspace: WorkspaceApplicationProviding {
    let pid: pid_t

    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: pid, bundleIdentifier: "hint.freshness.test")
    }
}

// MARK: - SuspendedHintAccess

private actor SuspendedHintAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) async throws -> ScanSnapshot {
        scanRequest = request
        scanWaiters.forEach { $0.resume() }
        scanWaiters = []
        return await withCheckedContinuation { continuation in
            scanContinuation = continuation
        }
    }

    func perform(_: TargetOperationRequest) async -> TargetOperationResult {
        .unsupported
    }

    func focusedRole(for _: pid_t) async -> String? {
        nil
    }

    func waitUntilScanStarted() async {
        guard scanRequest == nil else {
            return
        }
        await withCheckedContinuation { continuation in
            scanWaiters.append(continuation)
        }
    }

    func completeScan() {
        guard let request = scanRequest else {
            return
        }
        scanContinuation?.resume(returning: ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: [],
            metrics: .empty
        ))
        scanContinuation = nil
    }

    // MARK: - Private

    private var scanRequest: ScanRequest?
    private var scanContinuation: CheckedContinuation<ScanSnapshot, Never>?
    private var scanWaiters: [CheckedContinuation<Void, Never>] = []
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
