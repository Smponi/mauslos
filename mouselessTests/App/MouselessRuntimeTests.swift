@testable import mouseless
import XCTest

// MARK: - MouselessRuntimeTests

@MainActor
final class MouselessRuntimeTests: XCTestCase {
    func testStartAndStopOwnTheCompleteResourceLifecycle() async {
        let input = RecordingRuntimeInput()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(
            makeInput: { input },
            presentation: presentation
        )

        XCTAssertEqual(runtime.state, .disabled)
        let startResult = await runtime.start()
        XCTAssertEqual(startResult, .started)
        XCTAssertEqual(runtime.state, .running)
        XCTAssertEqual(input.startCount, 1)
        XCTAssertEqual(presentation.showCount, 1)

        await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testRepeatedStopIsIdempotent() async {
        let input = RecordingRuntimeInput()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)
        _ = await runtime.start()

        await runtime.stop(reason: .appDisabled)
        await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testReenableCreatesExactlyOneFreshInputResourceSet() async {
        let presentation = RecordingRuntimePresentation()
        var inputs: [RecordingRuntimeInput] = []
        let runtime = MouselessRuntime(
            makeInput: {
                let input = RecordingRuntimeInput()
                inputs.append(input)
                return input
            },
            presentation: presentation
        )

        _ = await runtime.start()
        await runtime.stop(reason: .appDisabled)
        _ = await runtime.start()

        XCTAssertEqual(inputs.count, 2)
        XCTAssertEqual(inputs.map(\.startCount), [1, 1])
        XCTAssertEqual(inputs[0].quiesceReasons, [.appDisabled])
        XCTAssertTrue(inputs[1].quiesceReasons.isEmpty)
        XCTAssertEqual(presentation.showCount, 2)
        XCTAssertEqual(runtime.state, .running)
    }

    func testSettingsChangesReachOnlyTheRunningInputResourceSet() async {
        let input = RecordingRuntimeInput()
        let runtime = MouselessRuntime(
            makeInput: { input },
            presentation: RecordingRuntimePresentation()
        )

        await runtime.settingsDidChange()
        XCTAssertEqual(input.settingsChangeCount, 0)

        _ = await runtime.start()
        await runtime.settingsDidChange()
        XCTAssertEqual(input.settingsChangeCount, 1)

        _ = await runtime.stop(reason: .appDisabled)
        await runtime.settingsDidChange()
        XCTAssertEqual(input.settingsChangeCount, 1)
    }

    func testEventTapStartFailureRollsBackEveryAcquiredResource() async {
        let input = RecordingRuntimeInput()
        input.startResult = false
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)

        let result = await runtime.start()

        XCTAssertEqual(result, .failed(.eventTapUnavailable))
        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.quiesceReasons, [.eventTapFailure])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(presentation.showCount, 0)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testStopReportsStoppingUntilBackgroundResourcesDrain() async {
        let input = RecordingRuntimeInput()
        input.suspendDrain = true
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)
        _ = await runtime.start()

        let stopTask = Task { await runtime.stop(reason: .appDisabled) }
        await input.waitUntilDrainStarted()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(presentation.hideCount, 1)

        input.resumeDrain()
        _ = await stopTask.value
        XCTAssertEqual(runtime.state, .disabled)
    }

    func testFailedDragReleaseRetainsOwnerAndRetryReachesDisabled() async {
        let input = RecordingRuntimeInput()
        input.quiesceResults = [.interactionReleaseFailed, .quiesced]
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)
        _ = await runtime.start()

        let firstResult = await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(firstResult, .failed(.interactionReleaseFailed))
        XCTAssertEqual(runtime.state, .failed(.interactionReleaseFailed))

        let retryResult = await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(retryResult, .stopped)
        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.quiesceReasons, [.appDisabled, .appDisabled])
    }

    func testOverlappingStopsJoinOneDrainBeforePublishingDisabled() async {
        let input = RecordingRuntimeInput()
        input.suspendDrain = true
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)
        _ = await runtime.start()

        let firstStop = Task { await runtime.stop(reason: .appDisabled) }
        await input.waitUntilDrainStarted()
        let secondStop = Task { await runtime.stop(reason: .eventTapFailure) }
        await Task.yield()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(input.drainCount, 1)

        input.resumeDrain()
        let firstResult = await firstStop.value
        let secondResult = await secondStop.value

        XCTAssertEqual(firstResult, .stopped)
        XCTAssertEqual(secondResult, .stopped)
        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.drainCount, 1)
    }

    func testOwnerDeinitQuiesceUsesTheCompleteSynchronousPath() async {
        let input = RecordingRuntimeInput()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, presentation: presentation)
        _ = await runtime.start()

        runtime.quiesceForOwnerDeinitialization()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(input.quiesceReasons, [.ownerDeinitialized])
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testRuntimeDeinitQuiescesEveryOwnedResource() async {
        let input = RecordingRuntimeInput()
        let presentation = RecordingRuntimePresentation()
        var runtime: MouselessRuntime? = MouselessRuntime(
            makeInput: { input },
            presentation: presentation
        )
        _ = await runtime?.start()

        runtime = nil

        XCTAssertEqual(input.quiesceReasons, [.ownerDeinitialized])
        XCTAssertEqual(presentation.hideCount, 1)
    }
}

// MARK: - RecordingRuntimeInput

@MainActor
private final class RecordingRuntimeInput: MouselessInputControlling {
    // MARK: - Internal

    var startResult = true
    var quiesceResults: [MouselessInputQuiesceResult] = []
    var suspendDrain = false
    private(set) var startCount = 0
    private(set) var quiesceReasons: [MouselessRuntimeStopReason] = []
    private(set) var drainCount = 0
    private(set) var settingsChangeCount = 0

    func start() -> Bool {
        startCount += 1
        return startResult
    }

    func quiesce(reason: MouselessRuntimeStopReason) -> MouselessInputQuiesceResult {
        quiesceReasons.append(reason)
        return quiesceResults.isEmpty ? .quiesced : quiesceResults.removeFirst()
    }

    func drain() async {
        drainCount += 1
        drainStarted = true
        drainWaiters.forEach { $0.resume() }
        drainWaiters = []
        guard suspendDrain else {
            return
        }
        await withCheckedContinuation { continuation in
            drainContinuation = continuation
        }
    }

    func settingsDidChange() async {
        settingsChangeCount += 1
    }

    func waitUntilDrainStarted() async {
        guard !drainStarted else {
            return
        }
        await withCheckedContinuation { continuation in
            drainWaiters.append(continuation)
        }
    }

    func resumeDrain() {
        suspendDrain = false
        drainContinuation?.resume()
        drainContinuation = nil
    }

    // MARK: - Private

    private var drainStarted = false
    private var drainContinuation: CheckedContinuation<Void, Never>?
    private var drainWaiters: [CheckedContinuation<Void, Never>] = []
}

// MARK: - RecordingRuntimePresentation

@MainActor
private final class RecordingRuntimePresentation: RuntimePresenting {
    private(set) var showCount = 0
    private(set) var hideCount = 0

    func show() {
        showCount += 1
    }

    func hide() {
        hideCount += 1
    }
}
