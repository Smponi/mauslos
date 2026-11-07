@testable import mouseless
import XCTest

// MARK: - ActionModeTaskDrainTests

final class ActionModeTaskDrainTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testShutdownDrainsEverySupersededNonCooperativeEffect() async {
        let access = ControlledActionAccess()
        let search = LatestActionSearchCoordinator()
        let controller = ActionModeController(
            settings: UserSettings.shared,
            access: access,
            workspace: NoApplicationProvider(),
            searchCoordinator: search,
            desktop: .fixture
        )
        let drainState = ActionDrainState()

        await seed(controller, search: search, match: makeMatch(pid: 41, title: "First"))
        controller.executeSelected()
        await access.waitUntilRequestCount(1)

        await seed(controller, search: search, match: makeMatch(pid: 42, title: "Second"))
        controller.executeSelectedContextMenu()
        await access.waitUntilRequestCount(2)
        controller.shutdown()

        let drainTask = Task { @MainActor in
            await controller.drain()
            drainState.didFinish = true
        }
        await Task.yield()

        XCTAssertFalse(drainState.didFinish)
        let operations = await access.requestedOperations()
        XCTAssertEqual(operations, [.press, .showMenu])

        await access.completeAll()
        await drainTask.value

        XCTAssertTrue(drainState.didFinish)
        let pendingRequestCount = await access.pendingRequestCount()
        XCTAssertEqual(pendingRequestCount, 0)
    }

    // MARK: - Private

    @MainActor
    private func seed(
        _ controller: ActionModeController,
        search: LatestActionSearchCoordinator,
        match: FuzzyMatch
    )
        async {
        controller.activate()
        controller.commit(ScanSnapshot(
            pid: match.item.target.identity.pid, generation: 1, targets: [match.item.target],
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: nil,
                visitedNodes: 0,
                axCalls: 0,
                axBatchCalls: 0,
                axRequestedAttributes: 0,
                resultCount: 1,
                mainThreadAXCalls: 0
            )
        ))
        await search.drain()
    }

    private func makeMatch(pid: pid_t, title: String) -> FuzzyMatch {
        let target = TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: pid,
                role: "AXButton",
                subrole: "",
                accessibilityIdentifier: title,
                expectedFrame: .zero,
                menuPath: [title]
            ),
            kind: .menuItem,
            frame: .zero,
            hint: "a",
            label: title,
            role: "AXButton",
            breadcrumb: [],
            shortcut: nil,
            isTextElement: false
        )
        return FuzzyMatch(
            item: ActionItem(
                target: target,
                title: title,
                description: nil,
                breadcrumb: [],
                source: .menu,
                frame: .zero,
                shortcut: nil,
                displayText: nil,
                isTextElement: false
            ),
            score: 0,
            matchedIndices: [],
            matchedDescriptionIndices: []
        )
    }
}

// MARK: - ActionDrainState

@MainActor
private final class ActionDrainState {
    var didFinish = false
}

// MARK: - NoApplicationProvider

@MainActor
private struct NoApplicationProvider: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        nil
    }
}

// MARK: - ControlledActionAccess

private actor ControlledActionAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) -> ScanSnapshot {
        ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: [],
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: nil,
                visitedNodes: 0,
                axCalls: 0,
                axBatchCalls: 0,
                axRequestedAttributes: 0,
                resultCount: 0,
                mainThreadAXCalls: 0
            )
        )
    }

    func perform(_ request: TargetOperationRequest) async -> TargetOperationResult {
        await withCheckedContinuation { continuation in
            requests.append((request.operation, continuation))
            resumeRequestWaitersIfNeeded()
        }
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    func waitUntilRequestCount(_ expectedCount: Int) async {
        guard requests.count < expectedCount else {
            return
        }
        await withCheckedContinuation { continuation in
            requestWaiters.append((expectedCount, continuation))
        }
    }

    func requestedOperations() -> [TargetOperation] {
        requests.map(\.operation)
    }

    func pendingRequestCount() -> Int {
        requests.count
    }

    func completeAll() {
        let pending = requests
        requests = []
        pending.forEach { $0.continuation.resume(returning: .performed) }
    }

    // MARK: - Private

    private typealias PendingRequest = (
        operation: TargetOperation,
        continuation: CheckedContinuation<TargetOperationResult, Never>
    )

    private var requests: [PendingRequest] = []
    private var requestWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    private func resumeRequestWaitersIfNeeded() {
        let ready = requestWaiters.filter { requests.count >= $0.count }
        requestWaiters.removeAll { requests.count >= $0.count }
        ready.forEach { $0.continuation.resume() }
    }
}
