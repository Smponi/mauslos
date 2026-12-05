import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - MotionEngineTests

/// `EventTapManager+Motion` with a manual frame clock: keys → frames → pointer/scroll output.
@MainActor
final class MotionEngineTests: XCTestCase {
    func testClockRunsOnlyWhileAMotionKeyIsHeld() {
        let fixture = MotionFixture()

        XCTAssertFalse(fixture.frames.isRunning, "idle: no display link")
        fixture.press(Key.right)
        XCTAssertTrue(fixture.frames.isRunning)
        XCTAssertEqual(fixture.frames.displayID, 1, "link on the display under the pointer")

        fixture.release(Key.right)
        XCTAssertFalse(fixture.frames.isRunning, "released: zero wakeups")
        XCTAssertEqual(fixture.frames.startCount, 1)
    }

    func testFramesMoveByElapsedTimeNotByTick() {
        let fixture = MotionFixture()
        fixture.press(Key.right)

        for frame in 1...120 {
            fixture.frames.fire(at: 10 + Double(frame) / 120)
        }

        let travelled = fixture.mouse.moveByCalledWith.reduce(0) { $0 + $1.dx }
        let profile = PointerMotionProfile(cruiseSpeed: PointerSpeed.defaultValue, accelerates: true)
        XCTAssertEqual(travelled, profile.distance(afterHolding: 1), accuracy: 1e-6)
        XCTAssertTrue(fixture.mouse.moveByCalledWith.allSatisfy { $0.dy == 0 })
    }

    func testShiftAfterEntrySelectsPrecisionSpeed() {
        let fixture = MotionFixture()
        fixture.press(Key.right)
        fixture.flags([Flags.rightOption, .maskShift])

        fixture.frames.fire(at: 10)

        XCTAssertEqual(fixture.manager.mode, .command, "⇧ added inside the layer keeps it (ADR 0008)")
        XCTAssertEqual(fixture.mouse.moveByCalledWith.last?.dx ?? 0, 125.0 / 120, accuracy: 1e-9)
    }

    func testDiagonalKeysAreNormalized() {
        let fixture = MotionFixture()
        fixture.press(Key.right)
        fixture.press(Key.up)

        fixture.frames.fire(at: 10)

        let step = fixture.mouse.moveByCalledWith.last ?? .zero
        XCTAssertEqual(hypot(step.dx, step.dy), 500.0 / 120, accuracy: 1e-9)
    }

    func testClockFollowsThePointerOntoAnotherDisplay() {
        let fixture = MotionFixture()
        fixture.press(Key.right)
        fixture.mouse.currentPosition = GlobalPoint(x: 1600, y: 100) // now on the external display

        fixture.frames.fire(at: 10)

        XCTAssertEqual(fixture.frames.displayID, 2)
        XCTAssertEqual(fixture.frames.retargets, [2])
    }

    func testDragMovementPostsDraggedEventsAlongDisplayEdges() {
        let fixture = MotionFixture()
        fixture.mouse.currentPosition = GlobalPoint(x: 100, y: 1)
        fixture.manager.interactionSession.beginDrag(at: fixture.mouse.currentPosition, modifiers: [])
        fixture.press(Key.up)

        fixture.frames.fire(at: 10)

        XCTAssertEqual(fixture.drags.events.last?.phase, .dragged)
        XCTAssertEqual(fixture.drags.events.last?.point, GlobalPoint(x: 100, y: 0), "slides along the top edge")
        XCTAssertTrue(fixture.mouse.moveByCalledWith.isEmpty, "no mouseMoved while dragging")
        fixture.manager.stop()
    }

    func testScrollFramesTargetTheScrollModeArea() {
        let fixture = MotionFixture()
        fixture.manager.mode = .scroll
        fixture.scroll.scrollTargetPoint = GlobalPoint(x: 300, y: 400)
        fixture.manager.scrollVectors[0x26] = CGVector(dx: 0, dy: -1)
        fixture.manager.startMotionIfNeeded()

        for frame in 1...10 {
            fixture.frames.fire(at: 10 + Double(frame) / 120)
        }

        XCTAssertFalse(fixture.mouse.scrolls.isEmpty)
        XCTAssertTrue(fixture.mouse.scrolls.allSatisfy { $0.location == GlobalPoint(x: 300, y: 400) && $0.dy < 0 })
        fixture.manager.stopMotion()
    }

    // MARK: Clicks

    func testHintClickHoversFirstThenClicksAfterTheLead() async {
        let fixture = MotionFixture(clickPolicy: ClickPolicy(hoverLead: .milliseconds(5)))
        fixture.manager.isRunning = true
        fixture.manager.enterHintMode()

        fixture.manager.hintModeDidSelectElement(at: GlobalPoint(x: 700, y: 300))

        XCTAssertEqual(fixture.mouse.moveToCalledWith, [GlobalPoint(x: 700, y: 300)])
        XCTAssertTrue(fixture.mouse.clicks.isEmpty, "the click waits for the hover lead")
        await fixture.manager.pendingEffectTask?.value
        XCTAssertEqual(fixture.mouse.clicks.map(\.location), [GlobalPoint(x: 700, y: 300)])
    }

    func testGridAndHintShareTheClickPolicy() {
        let fixture = MotionFixture(clickPolicy: .immediate)
        fixture.manager.isRunning = true
        fixture.manager.enterGridMode()

        fixture.manager.gridModeDidCommit(.at(GlobalPoint(x: 50, y: 60), intent: GridClickIntent(isRightClick: true)))

        XCTAssertEqual(fixture.mouse.moveToCalledWith, [GlobalPoint(x: 50, y: 60)])
        XCTAssertEqual(fixture.mouse.clicks.count, 1, "no extra 50-ms Grid delay any more")
    }

    func testCommandLayerClickHasNoHoverLead() {
        let fixture = MotionFixture()
        fixture.settings.modeClickConfig.normalMode = [:]
        fixture.settings.keyMapping[Key.space] = .doubleClick

        fixture.press(Key.space)

        XCTAssertEqual(fixture.mouse.clicks.map(\.click), [.double])
        XCTAssertNil(fixture.mouse.clicks.first?.location, "at the current position, immediately")
    }
}

// MARK: - MotionFixture

@MainActor
private final class MotionFixture {
    // MARK: - Lifecycle

    init(clickPolicy: ClickPolicy = .standard) {
        mouse.currentPosition = GlobalPoint(x: 700, y: 400)
        // MacBook primary + a same-height display on the right.
        let geometryProvider: () -> DisplayGeometry = { DisplayArrangement.all[0].geometry }
        settings.keyMapping[Key.right] = .moveRight
        settings.keyMapping[Key.up] = .moveUp
        manager = EventTapManager(
            mouseController: mouse,
            settings: settings,
            hintController: MockHintController(),
            gridController: MockGridController(),
            actionController: TestActionModeController(),
            scrollController: scroll,
            dragEventPoster: drags,
            frameDriver: frames,
            clickPolicy: clickPolicy,
            displayGeometry: geometryProvider
        )
        manager.isRunning = true
    }

    // MARK: - Internal

    let settings = MockSettings()
    let mouse = MockMouseController()
    let frames = ManualFrameDriver()
    let scroll = TestScrollModeController()
    let drags = MotionRecordingDragPoster()
    var manager: EventTapManager

    func press(_ keyCode: UInt16) {
        flags(Flags.rightOption)
        key(keyCode, down: true)
    }

    func release(_ keyCode: UInt16) {
        key(keyCode, down: false)
    }

    func flags(_ flags: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0x3D, keyDown: true) else {
            return XCTFail("event")
        }
        event.flags = flags
        manager.refreshRoutingSnapshot() // settings may have changed since the last event
        _ = manager.handleEvent(type: .flagsChanged, event: event)
        currentFlags = flags
    }

    func key(_ keyCode: UInt16, down: Bool) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down) else {
            return XCTFail("event")
        }
        event.flags = currentFlags
        manager.refreshRoutingSnapshot() // settings may have changed since the last event
        _ = manager.handleEvent(type: down ? .keyDown : .keyUp, event: event)
    }

    // MARK: - Private

    private var currentFlags: CGEventFlags = []
}

// MARK: - MotionRecordingDragPoster

@MainActor
private final class MotionRecordingDragPoster: DragEventPosting {
    private(set) var events: [DragMouseEvent] = []

    func post(_ event: DragMouseEvent) -> Bool {
        events.append(event)
        return true
    }
}

// MARK: - Key

private enum Key {
    static let right: UInt16 = 0x7C
    static let up: UInt16 = 0x7E
    static let space: UInt16 = 0x31
}

// MARK: - Flags

private enum Flags {
    /// Generic ⌥ plus the right-⌥ device bit (`NX_DEVICERALTKEYMASK`), as hardware reports it.
    static let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
}
