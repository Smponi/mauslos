@testable import mouseless
import XCTest

// MARK: - ScrollModeTargetValidationTests

final class ScrollModeTargetValidationTests: XCTestCase {
    @MainActor
    func testSelectionWaitsForLiveValidationAndFailsClosed() async {
        let access = ControlledScrollAccess()
        let delegate = ScrollValidationDelegate()
        let controller = ScrollModeController(
            settings: UserSettings.shared,
            access: access,
            workspace: FixedWorkspaceApplicationProvider(pid: 77)
        )
        controller.delegate = delegate

        controller.activate()
        await access.waitUntilValidationRequested()

        XCTAssertNil(controller.scrollTargetPoint)
        let requestedPID = await access.requestedPID()
        XCTAssertEqual(requestedPID, 77)

        await access.completeValidation(with: .staleTarget)
        await delegate.waitUntilCancelled()

        XCTAssertNil(controller.scrollTargetPoint)
        XCTAssertFalse(delegate.didSelectTarget)
        controller.deactivate()
    }

    @MainActor
    func testDeactivateRetainsNonCooperativeValidationUntilDrainCompletes() async {
        let access = ControlledScrollAccess()
        let controller = ScrollModeController(
            settings: UserSettings.shared,
            access: access,
            workspace: FixedWorkspaceApplicationProvider(pid: 77)
        )
        let drainState = ScrollDrainState()

        controller.activate()
        await access.waitUntilValidationRequested()
        controller.deactivate()

        let drainTask = Task { @MainActor in
            await controller.drain()
            drainState.didFinish = true
        }
        await Task.yield()

        XCTAssertFalse(drainState.didFinish)
        await access.completeValidation(with: .staleTarget)
        await drainTask.value
        XCTAssertTrue(drainState.didFinish)
    }
}

// MARK: - ScrollDrainState

@MainActor
private final class ScrollDrainState {
    var didFinish = false
}

// MARK: - FixedWorkspaceApplicationProvider

@MainActor
private struct FixedWorkspaceApplicationProvider: WorkspaceApplicationProviding {
    let pid: pid_t

    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: pid, bundleIdentifier: "test.scroll")
    }
}

// MARK: - ScrollValidationDelegate

@MainActor
private final class ScrollValidationDelegate: ScrollModeDelegate {
    // MARK: - Internal

    private(set) var didSelectTarget = false

    func scrollModeDidActivate() {}

    func scrollModeDidSelectTarget() {
        didSelectTarget = true
    }

    func scrollModeDidCancel() {
        didCancel = true
        cancellationWaiter?.resume()
        cancellationWaiter = nil
    }

    func waitUntilCancelled() async {
        guard !didCancel else {
            return
        }
        await withCheckedContinuation { continuation in
            cancellationWaiter = continuation
        }
    }

    // MARK: - Private

    private var didCancel = false
    private var cancellationWaiter: CheckedContinuation<Void, Never>?
}

// MARK: - ControlledScrollAccess

private actor ControlledScrollAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) -> ScanSnapshot {
        let frame = CGRect(x: 20, y: 30, width: 400, height: 300)
        let target = TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: request.pid,
                role: "AXScrollArea",
                subrole: "",
                accessibilityIdentifier: "scroll-target",
                expectedFrame: frame,
                menuPath: []
            ),
            kind: .scrollArea,
            frame: frame,
            hint: "a",
            label: nil,
            role: "AXScrollArea",
            breadcrumb: [],
            shortcut: nil,
            isTextElement: false
        )
        return ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: [target],
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: 0,
                visitedNodes: 1,
                axCalls: 1,
                axBatchCalls: 1,
                axRequestedAttributes: 0,
                resultCount: 1,
                mainThreadAXCalls: 0
            )
        )
    }

    func perform(_ request: TargetOperationRequest) async -> TargetOperationResult {
        await withCheckedContinuation { continuation in
            operationPID = request.target.identity.pid
            operationContinuation = continuation
            validationWaiters.forEach { $0.resume() }
            validationWaiters = []
        }
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    func waitUntilValidationRequested() async {
        guard operationContinuation == nil else {
            return
        }
        await withCheckedContinuation { continuation in
            validationWaiters.append(continuation)
        }
    }

    func requestedPID() -> pid_t? {
        operationPID
    }

    func completeValidation(with result: TargetOperationResult) {
        operationContinuation?.resume(returning: result)
        operationContinuation = nil
    }

    // MARK: - Private

    private var operationPID: pid_t?
    private var operationContinuation: CheckedContinuation<TargetOperationResult, Never>?
    private var validationWaiters: [CheckedContinuation<Void, Never>] = []
}
