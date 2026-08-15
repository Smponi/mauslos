@testable import mouseless
import XCTest

// MARK: - LatestScanCoordinatorTests

final class LatestScanCoordinatorTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testNewerGenerationDiscardsStaleResult() async {
        let source = ControlledScanSource()
        let coordinator = LatestScanCoordinator()
        var commits: [ScanSnapshot] = []

        let firstTask = coordinator.start(
            pid: 10,
            makeRequest: { makeRequest(pid: 10, generation: $0) },
            scan: { await source.result(for: $0) },
            commit: { commits.append($0) }
        )
        await source.waitUntilRequested(generation: 1)

        let secondTask = coordinator.start(
            pid: 20,
            makeRequest: { makeRequest(pid: 20, generation: $0) },
            scan: { await source.result(for: $0) },
            commit: { commits.append($0) }
        )
        await source.waitUntilRequested(generation: 2)

        await source.complete(generation: 2)
        await secondTask.value
        await source.complete(generation: 1)
        await firstTask.value

        XCTAssertEqual(commits.map(\.pid), [20])
        XCTAssertEqual(commits.map(\.generation), [2])
    }

    @MainActor
    func testCancelPreventsCommitAfterOperationReturns() async {
        let source = ControlledScanSource()
        let coordinator = LatestScanCoordinator()
        var commits: [ScanSnapshot] = []

        let task = coordinator.start(
            pid: 10,
            makeRequest: { makeRequest(pid: 10, generation: $0) },
            scan: { await source.result(for: $0) },
            commit: { commits.append($0) }
        )
        await source.waitUntilRequested(generation: 1)

        coordinator.cancel()
        await source.complete(generation: 1)
        await task.value

        XCTAssertTrue(commits.isEmpty)
    }

    // MARK: - Private

    @MainActor
    private func makeRequest(pid: pid_t, generation: UInt64) -> ScanRequest {
        ScanRequest(
            pid: pid,
            bundleIdentifier: nil,
            desktop: DesktopSnapshot(accessibilityFrames: [.zero]),
            configuration: AccessibilityScanConfiguration(
                scope: .hints,
                maxDepth: 1,
                maxResults: 1,
                hintCharacters: "a",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: generation,
            deadline: nil
        )
    }
}

// MARK: - ControlledScanSource

private actor ControlledScanSource {
    // MARK: - Internal

    func result(for request: ScanRequest) async -> ScanSnapshot {
        await withCheckedContinuation { continuation in
            resultContinuations[request.generation] = continuation
            let waiters = requestWaiters.removeValue(forKey: request.generation) ?? []
            waiters.forEach { $0.resume() }
        }
    }

    func waitUntilRequested(generation: UInt64) async {
        guard resultContinuations[generation] == nil else {
            return
        }
        await withCheckedContinuation { continuation in
            requestWaiters[generation, default: []].append(continuation)
        }
    }

    func complete(generation: UInt64) {
        guard let continuation = resultContinuations.removeValue(forKey: generation) else {
            return
        }
        continuation.resume(returning: ScanSnapshot(
            pid: generation == 1 ? 10 : 20,
            generation: generation,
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
        ))
    }

    // MARK: - Private

    private var resultContinuations: [UInt64: CheckedContinuation<ScanSnapshot, Never>] = [:]
    private var requestWaiters: [UInt64: [CheckedContinuation<Void, Never>]] = [:]
}
