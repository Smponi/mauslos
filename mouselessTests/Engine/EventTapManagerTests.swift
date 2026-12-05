//
//  EventTapManagerTests.swift
//  mouselessTests
//
//  Tests for EventTapManager
//

import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - EventTapManagerTests

@MainActor
final class EventTapManagerTests: XCTestCase {
    // MARK: - Internal

    func testActionModePassesKeyboardEventsToNativeEditor() throws {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        fixture.manager.enterActionMode()
        for flags: CGEventFlags in [[], .maskCommand, .maskShift, .maskAlternate, .maskControl] {
            for type: CGEventType in [.keyDown, .keyUp, .flagsChanged] {
                let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: type == .keyDown))
                event.flags = flags
                XCTAssertNotNil(fixture.manager.handleEvent(type: type, event: event))
                XCTAssertEqual(fixture.manager.mode, .action)
            }
        }
    }

    func testModeEntryPreservesHintPreparationAndPausesBackgroundWork() {
        let fixture = makeFixture()
        fixture.manager.enterHintMode()
        XCTAssertEqual(fixture.hint.pausePreparationCallCount, 1)
        XCTAssertEqual(fixture.hint.resumePreparationCallCount, 0)
        fixture.manager.exitHintMode()
        fixture.manager.enterActionMode()
        XCTAssertEqual(fixture.hint.pausePreparationCallCount, 2)
        fixture.manager.exitActionMode()
        XCTAssertEqual(fixture.hint.resumePreparationCallCount, 1)
    }

    func testMouseInputInvalidatesHintsOncePerBurstWithoutConsumingTheEvent() throws {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        let event = try XCTUnwrap(CGEvent(source: nil))
        for type in [
            CGEventType.scrollWheel,
            .leftMouseDown,
            .leftMouseUp,
            .leftMouseDragged,
            .rightMouseDown,
            .otherMouseDown,
        ] {
            XCTAssertNotNil(fixture.manager.handleEvent(type: type, event: event))
        }
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1, "one burst, one revocation")
    }

    func testModifierKeyFlagsAreCorrect() {
        XCTAssertEqual(ModifierKey.option.rawValue, 524_288)
        XCTAssertEqual(ModifierKey.command.rawValue, 1_048_576)
    }

    // MARK: - Helper Tests

    func testModifierKeyFlags() {
        // Verify modifier key flag values
        XCTAssertEqual(ModifierKey.option.rawValue, 524_288)
        XCTAssertEqual(ModifierKey.command.rawValue, 1_048_576)
        XCTAssertEqual(ModifierKey.control.rawValue, 262_144)
        XCTAssertEqual(ModifierKey.shift.rawValue, 131_072)
    }

    func testModifierKeyFlagConversion() {
        // Test CGEventFlags conversion
        let optionFlag = ModifierKey.option.flag
        XCTAssertEqual(optionFlag.rawValue, UInt64(ModifierKey.option.rawValue))
    }

    func testConstructionDoesNotStartVIMObservers() {
        let fixture = makeFixture()

        XCTAssertEqual(fixture.vim.activateCallCount, 0)
    }

    func testDisabledVIMPreferenceCreatesNoBackgroundResources() async {
        let settings = MockSettings()
        settings.vimModeConfig.enabled = false
        var controllers: [MockVIMModeController] = []
        let manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: MockHintController(),
            gridController: MockGridController(),
            makeVIMController: {
                let controller = MockVIMModeController()
                controllers.append(controller)
                return controller
            },
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController()
        )
        manager.isRunning = true

        await manager.settingsDidChange()

        XCTAssertTrue(controllers.isEmpty)
        XCTAssertNil(manager.vimController)
    }

    func testVIMOptInOwnsExactlyOneResourceSetAndDisableDrainsIt() async {
        let settings = MockSettings()
        settings.vimModeConfig.enabled = false
        var controllers: [MockVIMModeController] = []
        let manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: MockHintController(),
            gridController: MockGridController(),
            makeVIMController: {
                let controller = MockVIMModeController()
                controllers.append(controller)
                return controller
            },
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController()
        )
        manager.isRunning = true

        settings.vimModeConfig.enabled = true
        await manager.settingsDidChange()
        await manager.settingsDidChange()

        XCTAssertEqual(controllers.count, 1)
        XCTAssertEqual(controllers[0].activateCallCount, 1)
        XCTAssertEqual(controllers[0].deactivateCallCount, 0)

        settings.vimModeConfig.enabled = false
        await manager.settingsDidChange()

        XCTAssertEqual(controllers[0].deactivateCallCount, 1)
        XCTAssertEqual(controllers[0].drainCallCount, 1)
        XCTAssertNil(manager.vimController)

        settings.vimModeConfig.enabled = true
        await manager.settingsDidChange()

        XCTAssertEqual(controllers.count, 2)
        XCTAssertEqual(controllers[1].activateCallCount, 1)
    }

    func testInvalidationRelayReturnsToMainActorBeforeTeardown() async {
        let callback = expectation(description: "unexpected stop callback")
        let fixture = makeFixture {
            MainActor.preconditionIsolated()
            callback.fulfill()
        }
        let relay = fixture.manager.mainRelay

        await Task.detached {
            relay.receiveInvalidation()
        }.value
        await fulfillment(of: [callback], timeout: 30) // hang guard, not a timing expectation

        XCTAssertFalse(fixture.manager.isRunning)
    }

    func testQuiesceStopsEveryOwnedModeAndTransientInputResource() async {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        fixture.manager.movementVectors[1] = CGVector(dx: 1, dy: 0)
        fixture.manager.scrollVectors[2] = CGVector(dx: 0, dy: 1)
        fixture.manager.pendingG = true
        fixture.manager.startMotionIfNeeded()
        // The click waits for the hover lead; stopping must cancel it.
        fixture.manager.performClick(.left, at: GlobalPoint(x: 10, y: 10))

        fixture.manager.stop(reason: .appDisabled)
        await fixture.manager.drain()

        XCTAssertFalse(fixture.manager.isRunning)
        XCTAssertFalse(fixture.frames.isRunning)
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty)
        XCTAssertTrue(fixture.manager.scrollVectors.isEmpty)
        XCTAssertFalse(fixture.manager.pendingG)
        XCTAssertEqual(fixture.hint.deactivateCallCount, 1)
        XCTAssertEqual(fixture.grid.deactivateCallCount, 1)
        XCTAssertEqual(fixture.action.deactivateCallCount, 1)
        XCTAssertEqual(fixture.scroll.deactivateCallCount, 1)
        XCTAssertEqual(fixture.vim.deactivateCallCount, 1)
        XCTAssertEqual(fixture.mouse.clickCallCount, 0)
    }

    // MARK: - Private

    private func makeFixture(onUnexpectedStop: (() -> Void)? = nil) -> DragFixture {
        let mouse = MockMouseController()
        mouse.currentPosition = GlobalPoint(x: 240, y: 180)
        let settings = MockSettings()
        settings.dragModeModifierFlags = [.maskCommand, .maskShift]
        let hint = MockHintController()
        let grid = MockGridController()
        let vim = MockVIMModeController()
        let action = TestActionModeController()
        let scroll = TestScrollModeController()
        let poster = EventTapRecordingDragEventPoster()
        let frames = ManualFrameDriver()
        let manager = EventTapManager(
            mouseController: mouse,
            settings: settings,
            hintController: hint,
            gridController: grid,
            vimController: vim,
            actionController: action,
            scrollController: scroll,
            dragEventPoster: poster,
            frameDriver: frames,
            displayGeometry: { DisplayGeometry(appKitFrames: [CGRect(x: 0, y: 0, width: 1512, height: 982)]) },
            onUnexpectedStop: onUnexpectedStop
        )
        return DragFixture(
            manager: manager,
            settings: settings,
            mouse: mouse,
            hint: hint,
            grid: grid,
            vim: vim,
            action: action,
            scroll: scroll,
            poster: poster,
            frames: frames
        )
    }
}

// MARK: - DragFixture

@MainActor
private struct DragFixture {
    let manager: EventTapManager
    let settings: MockSettings
    let mouse: MockMouseController
    let hint: MockHintController
    let grid: MockGridController
    let vim: MockVIMModeController
    let action: TestActionModeController
    let scroll: TestScrollModeController
    let poster: EventTapRecordingDragEventPoster
    let frames: ManualFrameDriver
}

// MARK: - EventTapRecordingDragEventPoster

@MainActor
private final class EventTapRecordingDragEventPoster: DragEventPosting {
    private(set) var events: [DragMouseEvent] = []

    func post(_ event: DragMouseEvent) -> Bool {
        events.append(event)
        return true
    }
}

// MARK: - TestActionModeController

@MainActor
final class TestActionModeController: ActionModeControlling {
    weak var delegate: ActionModeDelegate?
    private(set) var isActive = false
    private(set) var deactivateCallCount = 0

    func activate() {
        isActive = true
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
    }
}

// MARK: - TestScrollModeController

@MainActor
final class TestScrollModeController: ScrollModeControlling {
    weak var delegate: ScrollModeDelegate?
    private(set) var isActive = false
    private(set) var deactivateCallCount = 0
    var scrollTargetPoint: GlobalPoint?

    func activate() {
        isActive = true
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
    }

    func handleChar(_: Character) -> Bool {
        false
    }

    func handleBackspace() -> Bool {
        false
    }
}

// MARK: - Display changes

extension EventTapManagerTests {
    func testDisplayChangeKeepsCommandLayerMovement() {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        fixture.manager.mode = .command
        fixture.manager.movementVectors[0x20] = CGVector(dx: 0, dy: -1)

        fixture.manager.displayConfigurationDidChange()

        XCTAssertEqual(fixture.manager.mode, .command)
        XCTAssertEqual(fixture.manager.movementVectors.count, 1)
        fixture.manager.stopMotion()
    }
}

// MARK: - Mouse input coalescing

extension EventTapManagerTests {
    func testThousandScrollEventsRevokePreparationOnce() throws {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        let event = try XCTUnwrap(CGEvent(source: nil))
        for _ in 0..<1000 {
            XCTAssertNotNil(fixture.manager.handleEvent(type: .scrollWheel, event: event))
        }
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1)

        // The quiet timer closes the burst; the next event revokes again.
        let activity = fixture.manager.router.preparationActivity
        XCTAssertTrue(activity.settleIfQuiet(quietPeriod: 0, at: .max))
        _ = fixture.manager.handleEvent(type: .scrollWheel, event: event)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 2)
    }

    func testOwnClicksAndDragFramesNeverRevokeButOwnScrollDoes() throws {
        let fixture = makeFixture()
        fixture.manager.isRunning = true
        let event = try XCTUnwrap(CGEvent(source: nil))
        MouselessEventMarker.mark(event)
        for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            _ = fixture.manager.handleEvent(type: type, event: event)
        }
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0, "a Hint-drag must not cancel itself")
        _ = fixture.manager.handleEvent(type: .scrollWheel, event: event)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1, "own scrolling moves the targets")
    }
}
