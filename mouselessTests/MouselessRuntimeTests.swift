@testable import mouseless
import XCTest

// MARK: - MouselessRuntimeTests

@MainActor
final class MouselessRuntimeTests: XCTestCase {
    func testStartAndStopOwnTheCompleteResourceLifecycle() async {
        let input = RecordingRuntimeInput()
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(
            makeInput: { input },
            cache: cache,
            presentation: presentation
        )

        XCTAssertEqual(runtime.state, .disabled)
        let startResult = await runtime.start()
        XCTAssertEqual(startResult, .started)
        XCTAssertEqual(runtime.state, .running)
        XCTAssertEqual(input.startCount, 1)
        XCTAssertEqual(cache.startCount, 1)
        XCTAssertEqual(presentation.showCount, 1)

        await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(cache.quiesceCount, 1)
        XCTAssertEqual(cache.drainCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testRepeatedStopIsIdempotent() async {
        let input = RecordingRuntimeInput()
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)
        cache.onDrainStart = {
            XCTAssertEqual(runtime.state, .stopping)
            XCTAssertEqual(input.quiesceReasons, [.appDisabled])
            XCTAssertEqual(cache.quiesceCount, 1)
            XCTAssertEqual(presentation.hideCount, 1)
        }
        _ = await runtime.start()

        await runtime.stop(reason: .appDisabled)
        await runtime.stop(reason: .appDisabled)

        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(cache.quiesceCount, 1)
        XCTAssertEqual(cache.drainCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testReenableCreatesExactlyOneFreshInputResourceSet() async {
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        var inputs: [RecordingRuntimeInput] = []
        let runtime = MouselessRuntime(
            makeInput: {
                let input = RecordingRuntimeInput()
                inputs.append(input)
                return input
            },
            cache: cache,
            presentation: presentation
        )

        _ = await runtime.start()
        await runtime.stop(reason: .appDisabled)
        _ = await runtime.start()

        XCTAssertEqual(inputs.count, 2)
        XCTAssertEqual(inputs.map(\.startCount), [1, 1])
        XCTAssertEqual(inputs[0].quiesceReasons, [.appDisabled])
        XCTAssertTrue(inputs[1].quiesceReasons.isEmpty)
        XCTAssertEqual(cache.startCount, 2)
        XCTAssertEqual(presentation.showCount, 2)
        XCTAssertEqual(runtime.state, .running)
    }

    func testSettingsChangesReachOnlyTheRunningInputResourceSet() async {
        let input = RecordingRuntimeInput()
        let runtime = MouselessRuntime(
            makeInput: { input },
            cache: RecordingRuntimeCache(),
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
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)

        let result = await runtime.start()

        XCTAssertEqual(result, .failed(.eventTapUnavailable))
        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.quiesceReasons, [.eventTapFailure])
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(cache.quiesceCount, 1)
        XCTAssertEqual(cache.drainCount, 1)
        XCTAssertEqual(presentation.showCount, 0)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testStopReportsStoppingUntilBackgroundResourcesDrain() async {
        let input = RecordingRuntimeInput()
        let cache = RecordingRuntimeCache()
        cache.suspendDrain = true
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)
        _ = await runtime.start()

        let stopTask = Task { await runtime.stop(reason: .appDisabled) }
        await cache.waitUntilDrainStarted()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(presentation.hideCount, 1)

        cache.resumeDrain()
        _ = await stopTask.value
        XCTAssertEqual(runtime.state, .disabled)
    }

    func testFailedDragReleaseRetainsOwnerAndRetryReachesDisabled() async {
        let input = RecordingRuntimeInput()
        input.quiesceResults = [.interactionReleaseFailed, .quiesced]
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)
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
        let cache = RecordingRuntimeCache()
        cache.suspendDrain = true
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)
        _ = await runtime.start()

        let firstStop = Task { await runtime.stop(reason: .appDisabled) }
        await cache.waitUntilDrainStarted()
        let secondStop = Task { await runtime.stop(reason: .eventTapFailure) }
        await Task.yield()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(input.quiesceReasons, [.appDisabled])
        XCTAssertEqual(cache.drainCount, 1)

        cache.resumeDrain()
        let firstResult = await firstStop.value
        let secondResult = await secondStop.value

        XCTAssertEqual(firstResult, .stopped)
        XCTAssertEqual(secondResult, .stopped)
        XCTAssertEqual(runtime.state, .disabled)
        XCTAssertEqual(input.drainCount, 1)
        XCTAssertEqual(cache.drainCount, 1)
    }

    func testOwnerDeinitQuiesceUsesTheCompleteSynchronousPath() async {
        let input = RecordingRuntimeInput()
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        let runtime = MouselessRuntime(makeInput: { input }, cache: cache, presentation: presentation)
        _ = await runtime.start()

        runtime.quiesceForOwnerDeinitialization()

        XCTAssertEqual(runtime.state, .stopping)
        XCTAssertEqual(input.quiesceReasons, [.ownerDeinitialized])
        XCTAssertEqual(cache.quiesceCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }

    func testRuntimeDeinitQuiescesEveryOwnedResource() async {
        let input = RecordingRuntimeInput()
        let cache = RecordingRuntimeCache()
        let presentation = RecordingRuntimePresentation()
        var runtime: MouselessRuntime? = MouselessRuntime(
            makeInput: { input },
            cache: cache,
            presentation: presentation
        )
        _ = await runtime?.start()

        runtime = nil

        XCTAssertEqual(input.quiesceReasons, [.ownerDeinitialized])
        XCTAssertEqual(cache.quiesceCount, 1)
        XCTAssertEqual(presentation.hideCount, 1)
    }
}

// MARK: - RecordingRuntimeInput

@MainActor
private final class RecordingRuntimeInput: MouselessInputControlling {
    var startResult = true
    var quiesceResults: [MouselessInputQuiesceResult] = []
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
    }

    func settingsDidChange() async {
        settingsChangeCount += 1
    }
}

// MARK: - RecordingRuntimeCache

@MainActor
private final class RecordingRuntimeCache: RuntimeCacheControlling {
    // MARK: - Internal

    private(set) var startCount = 0
    private(set) var quiesceCount = 0
    private(set) var drainCount = 0
    var suspendDrain = false
    var onDrainStart: (() -> Void)?

    func start() async throws {
        startCount += 1
    }

    func quiesce() {
        quiesceCount += 1
    }

    func drain() async {
        drainCount += 1
        onDrainStart?()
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
