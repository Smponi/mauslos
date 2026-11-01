//
//  MouseControllerTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - MouseControllerTests

/// Event sequences of the one click engine and pointer moves, recorded instead of posted (no real cursor movement).
@MainActor
final class MouseControllerTests: XCTestCase {
    // MARK: - Internal

    // MARK: Moves

    func testMoveToPostsMouseMovedAtClampedTargetWithoutModifiers() {
        let fixture = makeFixture()

        fixture.controller.moveTo(GlobalPoint(x: 5000, y: 300))

        XCTAssertEqual(fixture.poster.events.map(\.type), [.mouseMoved])
        XCTAssertEqual(fixture.poster.events.first?.location, GlobalPoint(x: 1511, y: 300))
        XCTAssertEqual(fixture.poster.events.first?.flags, [])
        XCTAssertEqual(fixture.controller.currentPosition, GlobalPoint(x: 1511, y: 300))
    }

    func testRelativeMoveCarriesDeltaAndFollowsDisplayEdges() {
        let fixture = makeFixture()
        fixture.poster.cursor = GlobalPoint(x: 100, y: 5)

        fixture.controller.move(by: CGVector(dx: 3, dy: -20))

        XCTAssertEqual(fixture.poster.events.first?.location, GlobalPoint(x: 103, y: 0))
        XCTAssertEqual(fixture.poster.events.first?.delta, CGVector(dx: 3, dy: -5))
    }

    func testTrackedPositionExpiresSoRealMouseMovementIsSeen() {
        let fixture = makeFixture()
        fixture.controller.moveTo(GlobalPoint(x: 400, y: 400))
        fixture.poster.cursor = GlobalPoint(x: 900, y: 600)

        XCTAssertEqual(fixture.controller.currentPosition, GlobalPoint(x: 400, y: 400))
        fixture.time += MouseController.trackedPositionLifetime

        XCTAssertEqual(fixture.controller.currentPosition, GlobalPoint(x: 900, y: 600))
    }

    // MARK: Clicks

    func testSingleClickPostsDownUpWithClickStateOne() {
        let fixture = makeFixture()

        fixture.controller.click(.left, at: GlobalPoint(x: 10, y: 20))

        XCTAssertEqual(fixture.poster.events.map(\.type), [.leftMouseDown, .leftMouseUp])
        XCTAssertEqual(fixture.poster.events.map(\.clickState), [1, 1])
        XCTAssertEqual(Set(fixture.poster.events.map(\.location)), [GlobalPoint(x: 10, y: 20)])
    }

    func testDoubleAndTripleClicksCountClickState() {
        let fixture = makeFixture()

        fixture.controller.click(MouseClick(count: 2), at: nil)
        XCTAssertEqual(fixture.poster.events.map(\.clickState), [1, 1, 2, 2])
        fixture.poster.events.removeAll()

        fixture.controller.click(MouseClick(count: 3), at: nil)
        XCTAssertEqual(fixture.poster.events.map(\.clickState), [1, 1, 2, 2, 3, 3])
        XCTAssertEqual(fixture.poster.events.map(\.type), [
            .leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp,
        ])
    }

    func testButtonsAndModifiers() {
        let fixture = makeFixture()

        fixture.controller.click(MouseClick(button: .right, modifiers: .maskCommand), at: nil)
        fixture.controller.click(MouseClick(button: .middle), at: nil)
        fixture.controller.click(MouseClick(button: .button5), at: nil)

        let events = fixture.poster.events
        XCTAssertEqual(events.map(\.type), [
            .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .otherMouseDown, .otherMouseUp,
        ])
        XCTAssertEqual(events[0].flags, .maskCommand)
        XCTAssertEqual(events[2].button, .center)
        XCTAssertNil(events[2].buttonNumber)
        XCTAssertEqual(events[4].buttonNumber, 4)
    }

    func testClickWithoutLocationUsesThePositionJustPosted() {
        let fixture = makeFixture()
        fixture.poster.cursor = GlobalPoint(x: 1, y: 1) // the system has not applied the move yet

        fixture.controller.moveTo(GlobalPoint(x: 300, y: 200))
        fixture.controller.click(.left, at: nil)

        XCTAssertEqual(fixture.poster.events.last?.location, GlobalPoint(x: 300, y: 200))
    }

    func testClickConfigMapsToClickCount() {
        let config = ClickActionConfig(mouseButton: .button4, clickType: .triple, intentionalModifiers: 0)

        let click = MouseClick(config)

        XCTAssertEqual(click.button, .button4)
        XCTAssertEqual(click.count, 3)
    }

    // MARK: Scroll

    func testZeroScrollIsNotPostedAndTargetLocationIsKept() {
        let fixture = makeFixture()

        fixture.controller.scroll(dx: 0, dy: 0, at: nil)
        fixture.controller.scroll(dx: 0, dy: -12, at: GlobalPoint(x: 50, y: 60))

        XCTAssertEqual(
            fixture.poster.scrolls,
            [SyntheticScrollEvent(dx: 0, dy: -12, location: GlobalPoint(x: 50, y: 60))]
        )
    }

    // MARK: - Private

    @MainActor
    private final class Fixture {
        // MARK: - Lifecycle

        init() {
            let clock = clock
            controller = MouseController(
                poster: poster,
                geometry: { DisplayGeometry(appKitFrames: [CGRect(x: 0, y: 0, width: 1512, height: 982)]) },
                clock: { clock.time }
            )
        }

        // MARK: - Internal

        final class Clock {
            var time: CFTimeInterval = 100
        }

        let poster = RecordingMouseEventPoster()
        let clock = Clock()
        let controller: MouseController

        var time: CFTimeInterval {
            get { clock.time }
            set { clock.time = newValue }
        }
    }

    private func makeFixture() -> Fixture {
        Fixture()
    }
}

// MARK: - RecordingMouseEventPoster

@MainActor
final class RecordingMouseEventPoster: MouseEventPosting {
    var events: [SyntheticMouseEvent] = []
    var scrolls: [SyntheticScrollEvent] = []
    var cursor = GlobalPoint(x: 500, y: 500)

    func post(_ events: [SyntheticMouseEvent]) {
        self.events += events
    }

    func post(_ scroll: SyntheticScrollEvent) {
        scrolls.append(scroll)
    }

    func cursorLocation() -> GlobalPoint {
        cursor
    }
}
