import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - KeyboardDragTests

/// Pick drag (Hint/Grid Drag: source → target → gesture) and its lifecycle. Frames come from a manual clock; nothing
/// is posted globally.
@MainActor
final class KeyboardDragTests: XCTestCase {
    // MARK: - Internal

    // MARK: Picking

    func testHintDragPressesNothingWhilePicking() {
        let fixture = KeyboardDragFixture()

        fixture.manager.enterHintMode(inDragMode: true)
        XCTAssertEqual(fixture.feedback.stages, [.pickSource(.hint)])

        fixture.manager.hintModeDidSelectElement(at: fixture.source)

        XCTAssertTrue(fixture.poster.events.isEmpty, "no button down until the target is picked")
        XCTAssertEqual(fixture.mouse.moveToCalledWith.last, fixture.source, "pointer hovers the picked source")
        XCTAssertEqual(fixture.hint.activateCallCount, 2, "labels come back for the target")
        XCTAssertEqual(fixture.manager.mode, .hint)
        XCTAssertEqual(fixture.feedback.stages.last, .pickTarget(.hint, source: fixture.source))
    }

    func testHintDragPlaysHardwareLikeGestureFromSourceToTarget() {
        let fixture = KeyboardDragFixture()

        fixture.manager.enterHintMode(inDragMode: true)
        fixture.manager.hintModeDidSelectElement(at: fixture.source)
        fixture.manager.hintModeDidSelectElement(at: fixture.target)

        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertTrue(fixture.gestureFrames.isRunning)
        XCTAssertEqual(fixture.feedback.stages.last, .dropping(source: fixture.source))
        fixture.playGesture()

        assertGesture(fixture, from: fixture.source, to: fixture.target)
        XCTAssertFalse(fixture.gestureFrames.isRunning, "clock stops with the gesture")
        XCTAssertEqual(fixture.feedback.dismissCount, 1)
    }

    func testGridDragPicksSourceThenTargetWithoutMovingThePointerToTheTarget() {
        let fixture = KeyboardDragFixture()

        fixture.manager.enterGridMode(inDragMode: true)
        fixture.manager.gridModeDidSelectPosition(fixture.source, action: .leftClick)
        XCTAssertEqual(fixture.grid.activateCallCount, 2)
        fixture.manager.gridModeDidMoveCursor(to: fixture.target)
        XCTAssertEqual(fixture.mouse.moveToCalledWith.last, fixture.source, "pointer stays on the marked source")

        fixture.manager.gridModeDidSelectPosition(fixture.target, action: .leftClick)
        fixture.playGesture()

        assertGesture(fixture, from: fixture.source, to: fixture.target)
        XCTAssertTrue(fixture.mouse.clicks.isEmpty, "a drag never clicks")
    }

    func testCancelWhilePickingPostsNothing() {
        let fixture = KeyboardDragFixture()

        fixture.manager.enterHintMode(inDragMode: true)
        fixture.manager.hintModeDidSelectElement(at: fixture.source)
        fixture.manager.hintModeDidCancel()

        XCTAssertTrue(fixture.poster.events.isEmpty)
        XCTAssertNil(fixture.manager.dragPick)
        XCTAssertGreaterThanOrEqual(fixture.feedback.dismissCount, 1)
    }

    func testBackspaceWithNothingTypedRepicksTheSource() {
        let fixture = KeyboardDragFixture()
        fixture.manager.enterHintMode(inDragMode: true)
        XCTAssertFalse(fixture.manager.repickDragSource(), "nothing to go back to before a source exists")

        fixture.manager.hintModeDidSelectElement(at: fixture.source)
        fixture.hint.handleBackspaceReturnValue = false
        fixture.manager.handleModeKey(.hint, KeyInput(kind: .keyDown, keyCode: 0x33, flags: []))

        XCTAssertEqual(fixture.manager.dragPick, DragPick(picker: .hint, source: nil))
        XCTAssertEqual(fixture.feedback.stages.last, .pickSource(.hint))
        XCTAssertEqual(fixture.hint.activateCallCount, 3)
        XCTAssertTrue(fixture.poster.events.isEmpty)
    }

    func testPlainHintSelectionStillClicks() {
        let fixture = KeyboardDragFixture()

        fixture.manager.enterHintMode()
        fixture.manager.hintModeDidSelectElement(at: fixture.target)

        XCTAssertTrue(fixture.poster.events.isEmpty)
        XCTAssertEqual(fixture.mouse.clicks.count, 1)
        XCTAssertTrue(fixture.feedback.stages.isEmpty)
    }

    // MARK: Lifecycle — an aborted gesture drops where it started

    func testDisableDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.stop(reason: .appDisabled) }
    }

    func testTapInvalidationDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.eventTapDidInvalidate() }
    }

    func testTapTimeoutDuringGestureReleasesAtSource() {
        assertAbort { fixture in
            fixture.manager.isRunning = true
            XCTAssertTrue(fixture.manager.reenableTapIfNeeded(type: .tapDisabledByTimeout))
        }
    }

    func testPermissionRevokeDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.stop(reason: .accessibilityPermissionRevoked) }
    }

    func testSleepDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.cancelActiveInteraction(reason: .systemSleep) }
    }

    func testTerminationDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.stop(reason: .appTermination) }
    }

    func testModeEntryDuringGestureReleasesAtSource() {
        assertAbort { $0.manager.enterActionMode() }
    }

    func testDisplayChangeDuringGestureReleasesAtSource() {
        assertAbort { fixture in
            fixture.manager.isRunning = true
            fixture.manager.displayConfigurationDidChange()
        }
    }

    func testRepeatedStopAfterAbortPostsNoSecondRelease() {
        let fixture = KeyboardDragFixture()
        fixture.startGestureWithButtonDown()

        fixture.manager.stop(reason: .appDisabled)
        fixture.manager.stop(reason: .appDisabled)

        XCTAssertEqual(fixture.poster.events.filter { $0.phase == .up }.count, 1)
    }

    // MARK: Live drag (Toggle Drag)

    func testToggleDragHoldsThenDropsAtThePointer() {
        let fixture = KeyboardDragFixture()
        let origin = fixture.mouse.currentPosition

        fixture.manager.handleDragCommand(modifiers: [])
        XCTAssertTrue(fixture.manager.interactionSession.isDragging)
        XCTAssertEqual(fixture.feedback.stages, [.holding(origin: origin)])

        fixture.mouse.currentPosition = fixture.target
        fixture.manager.handleDragCommand(modifiers: [])

        XCTAssertEqual(fixture.poster.events.map(\.phase), [.down, .up])
        XCTAssertEqual(fixture.poster.events.last?.point, fixture.target)
        XCTAssertEqual(fixture.feedback.dismissCount, 1)
    }

    func testToggleDragIsIgnoredWhileAGesturePlays() {
        let fixture = KeyboardDragFixture()
        fixture.startGestureWithButtonDown()
        let posted = fixture.poster.events.count

        fixture.manager.handleDragCommand(modifiers: [])

        XCTAssertEqual(fixture.poster.events.count, posted)
        XCTAssertTrue(fixture.manager.interactionSession.isDragging)
        fixture.manager.stop(reason: .appDisabled)
    }

    // MARK: - Private

    private func assertGesture(
        _ fixture: KeyboardDragFixture,
        from source: GlobalPoint,
        to target: GlobalPoint,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let events = fixture.poster.events
        let modifiers = fixture.settings.dragModeModifierFlags
        XCTAssertEqual(
            events.first,
            DragMouseEvent(phase: .down, point: source, modifiers: modifiers),
            file: file,
            line: line
        )
        XCTAssertEqual(events.last?.phase, .up, file: file, line: line)
        XCTAssertEqual(events.last?.point, target, file: file, line: line)
        let dragged = events.filter { $0.phase == .dragged }
        XCTAssertGreaterThanOrEqual(dragged.count, 10, "continuous path, not one jump", file: file, line: line)
        XCTAssertEqual(dragged.suffix(2).map(\.point), [target, target], "arrive, then settle", file: file, line: line)
        XCTAssertTrue(dragged.allSatisfy { $0.modifiers == modifiers }, file: file, line: line)
        let distances = dragged.map { $0.point.distanceSquared(to: target) }
        XCTAssertEqual(
            distances,
            distances.sorted(by: >=),
            "path never backs away from the target",
            file: file,
            line: line
        )
        XCTAssertFalse(fixture.manager.interactionSession.isDragging, file: file, line: line)
        XCTAssertNil(fixture.manager.dragGesture, file: file, line: line)
    }

    private func assertAbort(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ trigger: (KeyboardDragFixture) -> Void
    ) {
        let fixture = KeyboardDragFixture()
        fixture.startGestureWithButtonDown()
        XCTAssertNotEqual(fixture.poster.events.last?.point, fixture.source, "mid-path", file: file, line: line)

        trigger(fixture)

        let events = fixture.poster.events
        XCTAssertEqual(events.suffix(2).map(\.phase), [.dragged, .up], file: file, line: line)
        XCTAssertEqual(events.suffix(2).map(\.point), [fixture.source, fixture.source], file: file, line: line)
        XCTAssertEqual(events.filter { $0.phase == .up }.count, 1, file: file, line: line)
        XCTAssertFalse(fixture.manager.interactionSession.isDragging, file: file, line: line)
        XCTAssertFalse(fixture.gestureFrames.isRunning, file: file, line: line)
        XCTAssertNil(fixture.manager.dragGesture, file: file, line: line)
        XCTAssertNil(fixture.manager.dragPick, file: file, line: line)
    }
}

// MARK: - KeyboardDragFixture

@MainActor
private final class KeyboardDragFixture {
    // MARK: - Lifecycle

    init() {
        mouse.currentPosition = GlobalPoint(x: 240, y: 180)
        settings.dragModeModifierFlags = [.maskAlternate]
        manager = EventTapManager(
            mouseController: mouse,
            settings: settings,
            hintController: hint,
            gridController: grid,
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController(),
            dragEventPoster: poster,
            frameDriver: ManualFrameDriver(),
            gestureFrameDriver: gestureFrames,
            dragFeedback: feedback,
            clickPolicy: .immediate
        ) { DisplayGeometry(appKitFrames: [CGRect(x: 0, y: 0, width: 1512, height: 982)]) }
    }

    // MARK: - Internal

    let source = GlobalPoint(x: 300, y: 200)
    let target = GlobalPoint(x: 900, y: 640)
    let mouse = MockMouseController()
    let settings = MockSettings()
    let hint = MockHintController()
    let grid = MockGridController()
    let poster = KeyboardDragRecordingPoster()
    let gestureFrames = ManualFrameDriver()
    let feedback = RecordingDragFeedback()
    let manager: EventTapManager

    /// Fires 120-Hz frames until the gesture ends (bounded: a stuck gesture fails the test instead of hanging).
    func playGesture() {
        for _ in 0..<600 where gestureFrames.isRunning {
            fireFrame()
        }
    }

    /// Picks source and target, then plays until the button is down and the pointer is part-way along the path.
    func startGestureWithButtonDown() {
        manager.enterHintMode(inDragMode: true)
        manager.hintModeDidSelectElement(at: source)
        manager.hintModeDidSelectElement(at: target)
        for _ in 0..<600 where poster.events.filter({ $0.phase == .dragged }).count < 8 {
            fireFrame()
        }
    }

    // MARK: - Private

    private var time: CFTimeInterval = 100

    private func fireFrame() {
        time += 1.0 / 120
        gestureFrames.fire(at: time)
    }
}

// MARK: - KeyboardDragRecordingPoster

@MainActor
private final class KeyboardDragRecordingPoster: DragEventPosting {
    private(set) var events: [DragMouseEvent] = []

    func post(_ event: DragMouseEvent) -> Bool {
        events.append(event)
        return true
    }
}

// MARK: - RecordingDragFeedback

@MainActor
private final class RecordingDragFeedback: DragFeedbackPresenting {
    private(set) var stages: [DragStage] = []
    private(set) var dismissCount = 0

    func present(_ stage: DragStage) {
        stages.append(stage)
    }

    func dismiss() {
        dismissCount += 1
    }
}
