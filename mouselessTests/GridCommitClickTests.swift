import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - GridCommitClickTests

/// Main side: Grid's commit click, and the follow-up clicks the echo posts at the same spot.
@MainActor
final class GridCommitClickTests: XCTestCase {
    // MARK: - Internal

    override func setUp() async throws {
        try await super.setUp()
        manager.isRunning = true
        mouse.currentPosition = GlobalPoint(x: 320, y: 240)
    }

    func testSpaceCommitClicksAtThePointerNotTheCellCenter() {
        manager.enterGridMode()

        manager.gridModeDidCommit(commit(.pointer))

        XCTAssertEqual(mouse.clicks.map(\.location), [GlobalPoint(x: 320, y: 240)])
        XCTAssertEqual(mouse.clicks.map(\.click), [.left])
    }

    func testControlCommitRightClicksEvenWithTheDefaultSpaceClickConfig() {
        manager.enterGridMode()

        manager.gridModeDidCommit(commit(.pointer, intent: GridClickIntent(isRightClick: true)))

        XCTAssertEqual(mouse.rightClickCallCount, 1, "the old ⇧ modifier lost to gridMode[Space]")
        XCTAssertNil(manager.pendingClickEcho, "no echo for right clicks")
    }

    func testSpaceAgainPostsTheDoubleAndTripleClickAtTheSameSpot() throws {
        manager.enterGridMode()
        manager.gridModeDidCommit(commit(.pointer))

        try space()
        try space()
        try space()

        XCTAssertEqual(mouse.clicks.map(\.click.firstClickState), [1, 2, 3])
        XCTAssertEqual(
            mouse.clicks.map(\.location),
            Array(repeating: GlobalPoint?.some(GlobalPoint(x: 320, y: 240)), count: 3)
        )
    }

    func testTypingAfterTheClickEndsTheEcho() throws {
        manager.enterGridMode()
        manager.gridModeDidCommit(commit(.pointer))

        let letter = try keyEvent(0x00, down: true)
        let space = try keyEvent(0x31, down: true)

        let letterPassed = manager.handleEvent(type: .keyDown, event: letter) != nil
        XCTAssertTrue(letterPassed, "the key reaches the app")
        XCTAssertNil(manager.pendingClickEcho)
        let spacePassed = manager.handleEvent(type: .keyDown, event: space) != nil
        XCTAssertTrue(spacePassed, "a plain space")
        XCTAssertEqual(mouse.clicks.count, 1)
    }

    // MARK: - Private

    private final class Clock: @unchecked Sendable {
        var now: CFTimeInterval = 100
    }

    private let mouse = MockMouseController()
    private let clock = Clock()
    private lazy var manager = makeManager()

    private func makeManager() -> EventTapManager {
        let clock = clock
        return EventTapManager(
            mouseController: mouse,
            settings: MockSettings(),
            hintController: MockHintController(),
            gridController: MockGridController(),
            actionController: TestActionModeController(),
            clickEchoInterval: { 0.5 },
            clickPolicy: .immediate,
            displayGeometry: { DisplayArrangement.all[0].geometry },
            clock: { clock.now }
        )
    }

    private func commit(_ target: GridCommit.Target, intent: GridClickIntent = .plain) -> GridCommit {
        GridCommit(
            target: target,
            cellCenter: GlobalPoint(x: 300, y: 250),
            cell: GlobalRect(x: 220, y: 230, width: 160, height: 40),
            intent: intent
        )
    }

    private func space() throws {
        clock.now += 0.2
        _ = try manager.handleEvent(type: .keyDown, event: keyEvent(0x31, down: true))
        _ = try manager.handleEvent(type: .keyUp, event: keyEvent(0x31, down: false))
    }

    private func keyEvent(_ keyCode: UInt16, down: Bool) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down))
        event.flags = []
        return event
    }
}
