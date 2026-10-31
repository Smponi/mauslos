@testable import mouseless
import XCTest

// MARK: - PermissionFlowTests

@MainActor
final class PermissionFlowTests: XCTestCase {
    func testUntrustedNeverAttemptsStart() async {
        let fake = FakePermissionEnvironment()
        let flow = fake.makeFlow()

        await flow.refresh()

        XCTAssertEqual(flow.stage, .needsAccessibility)
        XCTAssertEqual(fake.startAttempts, 0)
    }

    func testGrantStartsRuntimeWithoutRelaunch() async {
        let fake = FakePermissionEnvironment()
        let flow = fake.makeFlow()
        await flow.refresh()

        fake.trusted = true
        await flow.refresh()

        XCTAssertEqual(flow.stage, .ready)
        XCTAssertEqual(fake.startAttempts, 1)
    }

    func testSingleTapFailureRetriesBeforeShowingHelp() async {
        let fake = FakePermissionEnvironment()
        fake.trusted = true
        fake.results = [.failed(.eventTapUnavailable), .started]
        let flow = fake.makeFlow()

        await flow.refresh()
        XCTAssertEqual(flow.stage, .starting, "First failure right after a grant is often a TCC race")

        await flow.refresh()
        XCTAssertEqual(flow.stage, .ready)
        XCTAssertEqual(fake.startAttempts, 2)
    }

    func testRepeatedTapFailureDespiteTrustShowsHelpAndKeepsRetrying() async {
        let fake = FakePermissionEnvironment()
        fake.trusted = true
        fake.results = [.failed(.eventTapUnavailable), .failed(.eventTapUnavailable), .started]
        let flow = fake.makeFlow()

        await flow.refresh()
        await flow.refresh()
        XCTAssertEqual(flow.stage, .eventTapUnavailable)

        // User fixes Input Monitoring; the next tick recovers without a relaunch.
        await flow.refresh()
        XCTAssertEqual(flow.stage, .ready)
    }

    func testRevocationResetsFailureCount() async {
        let fake = FakePermissionEnvironment()
        fake.trusted = true
        fake.results = [.failed(.eventTapUnavailable), .failed(.eventTapUnavailable)]
        let flow = fake.makeFlow()
        await flow.refresh()

        fake.trusted = false
        await flow.refresh()
        XCTAssertEqual(flow.stage, .needsAccessibility)

        fake.trusted = true
        await flow.refresh()
        XCTAssertEqual(flow.stage, .starting, "Counter restarts after revocation")
    }

    func testAlreadyRunningIsReadyWithoutStart() async {
        let fake = FakePermissionEnvironment()
        fake.running = true
        let flow = fake.makeFlow()

        await flow.refresh()

        XCTAssertEqual(flow.stage, .ready)
        XCTAssertEqual(fake.startAttempts, 0)
    }

    func testCancelledTransitionIsNotCountedAsTapFailure() async {
        let fake = FakePermissionEnvironment()
        fake.trusted = true
        fake.results = [.failed(.transitionCancelled), .failed(.transitionCancelled), .failed(.eventTapUnavailable)]
        let flow = fake.makeFlow()

        await flow.refresh()
        await flow.refresh()
        await flow.refresh()

        XCTAssertEqual(flow.stage, .starting)
    }

    func testConcurrentRefreshJoinsInFlightEvaluation() async {
        let fake = FakePermissionEnvironment()
        fake.trusted = true
        fake.startDelay = .milliseconds(20)
        let flow = fake.makeFlow()

        async let first: Void = flow.refresh()
        async let second: Void = flow.refresh()
        _ = await (first, second)

        XCTAssertEqual(flow.stage, .ready, "Second caller must see the joined result, not a stale stage")
        XCTAssertEqual(fake.startAttempts, 1)
    }

    func testPollingStopsOnceReady() async throws {
        let fake = FakePermissionEnvironment()
        let flow = fake.makeFlow()
        flow.startPolling(interval: .milliseconds(5))
        XCTAssertTrue(flow.isPolling)

        fake.trusted = true
        for _ in 0..<200 where flow.isPolling {
            try await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertEqual(flow.stage, .ready)
        XCTAssertFalse(flow.isPolling)
        XCTAssertEqual(fake.startAttempts, 1)
    }
}

// MARK: - FakePermissionEnvironment

@MainActor
private final class FakePermissionEnvironment {
    var trusted = false
    var running = false
    var results: [MouselessRuntimeStartResult] = []
    var startDelay: Duration?
    private(set) var startAttempts = 0

    func makeFlow() -> PermissionFlow {
        PermissionFlow(
            isTrusted: { [weak self] in self?.trusted ?? false },
            isRuntimeRunning: { [weak self] in self?.running ?? false },
            startRuntime: { [weak self] in
                guard let self else {
                    return .failed(.transitionCancelled)
                }
                startAttempts += 1
                if let startDelay {
                    try? await Task.sleep(for: startDelay)
                }
                let result = results.isEmpty ? .started : results.removeFirst()
                if result == .started {
                    running = true
                }
                return result
            }
        )
    }
}
