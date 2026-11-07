@testable import mouseless
import XCTest

// MARK: - ActionSearchPipelineTests

final class ActionSearchPipelineTests: XCTestCase {
    // MARK: - Internal

    func testSearchPreservesMatchingRankingAndStableTieBreaks() async {
        let worker = ActionSearchWorker()
        let items = [
            makeItem(identity: "title-first", title: "AB", description: nil, breadcrumb: []),
            makeItem(identity: "title-second", title: "AB", description: nil, breadcrumb: []),
            makeItem(identity: "description", title: "ZZ", description: "AB", breadcrumb: []),
            makeItem(identity: "breadcrumb", title: "ZZ", description: nil, breadcrumb: ["AB"]),
        ]

        await worker.replaceItems(items, dataGeneration: 1)
        let response = await worker.search(ActionSearchRequest(
            dataGeneration: 1,
            queryGeneration: 1,
            query: "ab"
        ))

        XCTAssertEqual(
            response?.matches.map(\.item.target.identity.accessibilityIdentifier),
            ["title-first", "title-second", "description", "breadcrumb"]
        )
        XCTAssertEqual(response?.matches.map(\.score), [73, 73, 73, 36])
        XCTAssertEqual(response?.matches[0].matchedIndices, [0, 1])
        XCTAssertEqual(response?.matches[1].matchedIndices, [0, 1])
        XCTAssertEqual(response?.matches[2].matchedDescriptionIndices, [0, 1])
        XCTAssertEqual(response?.matches[3].matchedIndices, [])
        XCTAssertEqual(response?.matches[3].matchedDescriptionIndices, [])
    }

    @MainActor
    func testIndexAndSearchRunOffMainActorWithBoundedMaterialization() async {
        let worker = ActionSearchWorker()
        let items = (0..<300).map { index in
            makeItem(
                identity: "candidate-\(index)",
                title: "Action \(index)",
                description: nil,
                breadcrumb: []
            )
        }

        await worker.replaceItems(items, dataGeneration: 1)
        let response = await worker.search(ActionSearchRequest(
            dataGeneration: 1,
            queryGeneration: 1,
            query: "a"
        ))

        XCTAssertEqual(response?.metrics.candidateCount, 300)
        XCTAssertEqual(response?.metrics.normalizedFieldCount, 300)
        XCTAssertEqual(response?.metrics.evaluatedCandidateCount, 300)
        XCTAssertEqual(response?.metrics.matchedCandidateCount, 300)
        XCTAssertEqual(response?.metrics.retainedMatchCount, 100)
        XCTAssertEqual(response?.metrics.materializedMatchCount, 100)
        XCTAssertEqual(response?.metrics.mainThreadIndexPreparationCount, 0)
        XCTAssertEqual(response?.metrics.mainThreadEvaluationCount, 0)
        XCTAssertEqual(response?.matches.count, 100)
    }

    func testDifferentQueriesRemainIndependentAndDeterministic() async {
        let worker = ActionSearchWorker()
        let items = [
            makeItem(identity: "alpha", title: "Alpha", description: nil, breadcrumb: []),
            makeItem(identity: "zulu", title: "Zulu", description: nil, breadcrumb: []),
        ]
        await worker.replaceItems(items, dataGeneration: 1)

        let firstAlpha = await worker.search(request(generation: 1, query: "a"))
        let zulu = await worker.search(request(generation: 2, query: "z"))
        let secondAlpha = await worker.search(request(generation: 3, query: "a"))

        XCTAssertEqual(firstAlpha?.matches.map(\.item.id), secondAlpha?.matches.map(\.item.id))
        XCTAssertEqual(zulu?.matches.map(\.item.target.identity.accessibilityIdentifier), ["zulu"])
    }

    func testEmptyQueryAndEmptyCandidatesHaveDeterministicResults() async {
        let worker = ActionSearchWorker()
        let items = [
            makeItem(identity: "hint", title: "A", description: nil, breadcrumb: [], source: .hint),
            makeItem(identity: "menu-first", title: "File", description: nil, breadcrumb: [], source: .menu),
            makeItem(identity: "menu-second", title: "Edit", description: nil, breadcrumb: [], source: .menu),
        ]
        await worker.replaceItems(items, dataGeneration: 1)

        let response = await worker.search(request(generation: 1, query: ""))

        XCTAssertEqual(
            response?.matches.map(\.item.target.identity.accessibilityIdentifier),
            ["menu-first", "menu-second", "hint"]
        )

        await worker.replaceItems([], dataGeneration: 2)
        let empty = await worker.search(ActionSearchRequest(
            dataGeneration: 2,
            queryGeneration: 1,
            query: "anything"
        ))
        XCTAssertEqual(empty?.matches.count, 0)
        XCTAssertEqual(empty?.metrics.candidateCount, 0)
    }

    @MainActor
    func testNewQueryOvertakesRunningQueryAndOnlyLatestCommits() async {
        let source = ControlledActionSearchSource()
        let coordinator = LatestActionSearchCoordinator(
            prepare: { _, _ in },
            search: { await source.response(for: $0) }
        )
        var commits: [String] = []
        let commit: LatestActionSearchCoordinator.Commit = { response in
            MainActor.preconditionIsolated()
            commits.append(response.request.query)
        }

        coordinator.replaceItems([], query: "old", commit: commit)
        await source.waitUntilRequested(query: "old")
        coordinator.updateQuery("new", commit: commit)
        await source.waitUntilRequested(query: "new")

        await source.complete(query: "new", response: makeResponse(query: "new", generation: 2))
        await source.complete(query: "old", response: makeResponse(query: "old", generation: 1))
        await coordinator.drain()

        XCTAssertEqual(commits, ["new"])
    }

    @MainActor
    func testCancellationPreventsNonCooperativeStaleCommit() async {
        let source = ControlledActionSearchSource()
        let coordinator = LatestActionSearchCoordinator(
            prepare: { _, _ in },
            search: { await source.response(for: $0) }
        )
        var commits: [String] = []

        coordinator.replaceItems([], query: "old") { commits.append($0.request.query) }
        await source.waitUntilRequested(query: "old")
        coordinator.cancel()
        await source.complete(query: "old", response: makeResponse(query: "old", generation: 1))
        await coordinator.drain()

        XCTAssertTrue(commits.isEmpty)
    }

    @MainActor
    func testActionControllerCommitsInitialAndFilteredResultsThroughSearchPipeline() async {
        let coordinator = LatestActionSearchCoordinator()
        let controller = ActionModeController(
            settings: UserSettings.shared,
            access: ActionSearchSnapshotAccess(),
            workspace: ActionSearchApplicationProvider(),
            searchCoordinator: coordinator,
            queryDebounce: {},
            desktop: .fixture
        )
        defer { controller.deactivate() }

        controller.activate()
        await controller.drain()

        XCTAssertFalse(controller.isLoading)
        XCTAssertEqual(
            controller.filteredItems.map(\.item.target.identity.accessibilityIdentifier),
            ["menu-zulu", "hint-alpha"]
        )

        controller.updateQuery("zulu")
        await controller.drain()

        XCTAssertEqual(
            controller.filteredItems.map(\.item.target.identity.accessibilityIdentifier),
            ["menu-zulu"]
        )
        XCTAssertEqual(controller.selectedIndex, 0)
        XCTAssertEqual(coordinator.metrics.committedResponses, 2)
    }

    // MARK: - Private

    private func makeItem(
        identity: String,
        title: String,
        description: String?,
        breadcrumb: [String],
        source: ActionSource = .hint
    )
        -> ActionItem {
        let target = TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: 1,
                role: "AXButton",
                subrole: "",
                accessibilityIdentifier: identity,
                expectedFrame: .zero,
                menuPath: []
            ),
            kind: .clickable,
            frame: .zero,
            hint: "a",
            label: identity,
            role: "AXButton",
            breadcrumb: [],
            shortcut: nil,
            isTextElement: false
        )
        return ActionItem(
            target: target,
            title: title,
            description: description,
            breadcrumb: breadcrumb,
            source: source,
            frame: .zero,
            shortcut: nil,
            displayText: identity,
            isTextElement: false
        )
    }

    private func request(generation: UInt64, query: String) -> ActionSearchRequest {
        ActionSearchRequest(dataGeneration: 1, queryGeneration: generation, query: query)
    }

    private func makeResponse(query: String, generation: UInt64) -> ActionSearchResponse {
        ActionSearchResponse(
            request: request(generation: generation, query: query),
            matches: [],
            metrics: ActionSearchMetrics(
                candidateCount: 0,
                normalizedFieldCount: 0,
                normalizedCharacterCount: 0,
                evaluatedCandidateCount: 0,
                matchedCandidateCount: 0,
                retainedMatchCount: 0,
                materializedMatchCount: 0,
                rankingComparisonCount: 0,
                mainThreadIndexPreparationCount: 0,
                mainThreadEvaluationCount: 0
            )
        )
    }
}

// MARK: - ControlledActionSearchSource

private actor ControlledActionSearchSource {
    // MARK: - Internal

    func response(for request: ActionSearchRequest) async -> ActionSearchResponse? {
        await withCheckedContinuation { continuation in
            pending[request.query] = continuation
            let ready = waiters.removeValue(forKey: request.query) ?? []
            ready.forEach { $0.resume() }
        }
    }

    func waitUntilRequested(query: String) async {
        guard pending[query] == nil else {
            return
        }
        await withCheckedContinuation { continuation in
            waiters[query, default: []].append(continuation)
        }
    }

    func complete(query: String, response: ActionSearchResponse) {
        pending.removeValue(forKey: query)?.resume(returning: response)
    }

    // MARK: - Private

    private var pending: [String: CheckedContinuation<ActionSearchResponse?, Never>] = [:]
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]
}

// MARK: - ActionSearchSnapshotAccess

private actor ActionSearchSnapshotAccess: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) -> ScanSnapshot {
        ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: [
                makeTarget(
                    identity: "hint-alpha",
                    kind: .clickable,
                    hint: "a",
                    label: "Alpha Button"
                ),
                makeTarget(
                    identity: "menu-zulu",
                    kind: .menuItem,
                    hint: "",
                    label: "Zulu Menu"
                ),
            ],
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: nil,
                visitedNodes: 2,
                axCalls: 0,
                axBatchCalls: 0,
                axRequestedAttributes: 0,
                resultCount: 2,
                mainThreadAXCalls: 0
            )
        )
    }

    func perform(_: TargetOperationRequest) -> TargetOperationResult {
        .performed
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    // MARK: - Private

    private func makeTarget(
        identity: String,
        kind: AccessibilityTargetKind,
        hint: String,
        label: String
    )
        -> TargetSnapshot {
        TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: 7,
                role: kind == .menuItem ? "AXMenuItem" : "AXButton",
                subrole: "",
                accessibilityIdentifier: identity,
                expectedFrame: .zero,
                menuPath: kind == .menuItem ? [label] : []
            ),
            kind: kind,
            frame: kind == .menuItem ? nil : .zero,
            hint: hint,
            label: label,
            role: kind == .menuItem ? "AXMenuItem" : "AXButton",
            breadcrumb: kind == .menuItem ? [label] : [],
            shortcut: nil,
            isTextElement: false
        )
    }
}

// MARK: - ActionSearchApplicationProvider

@MainActor
private struct ActionSearchApplicationProvider: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: 7, bundleIdentifier: "test.actions")
    }
}
