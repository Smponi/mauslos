import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - ClickEchoTests

/// The router side of the click echo: Space inside the window is the next click, anything else ends it and routes
/// as if there had been no echo.
final class ClickEchoTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        router = InputRouter()
        router.start()
        router.armClickEcho(interval: 0.5, remaining: 2, now: now)
    }

    func testSpaceInsideTheWindowIsTheNextClickAndItsKeyUpIsPaired() {
        XCTAssertEqual(key(Self.space, .keyDown), .consume)
        XCTAssertEqual(takeEffects(), [.clickEcho])
        XCTAssertEqual(key(Self.space, .keyUp), .consume, "Invariant 11")
    }

    func testEachClickRestartsTheWindowLikeAMouse() {
        now += 0.4
        XCTAssertEqual(key(Self.space, .keyDown), .consume)
        key(Self.space, .keyUp)
        now += 0.4
        XCTAssertEqual(key(Self.space, .keyDown), .consume, "0.8 s after the first, 0.4 s after the second")
    }

    func testTripleClickIsTheLast() {
        key(Self.space, .keyDown)
        key(Self.space, .keyUp)
        key(Self.space, .keyDown)
        key(Self.space, .keyUp)
        _ = takeEffects()

        XCTAssertEqual(key(Self.space, .keyDown), .passThrough)
        XCTAssertNil(router.clickEcho)
    }

    func testAnotherKeyEndsTheEchoAndReachesTheApp() {
        XCTAssertEqual(key(Self.letter, .keyDown), .passThrough, "typing right after a click is never swallowed")
        XCTAssertEqual(takeEffects(), [.clickEchoEnded])
        XCTAssertEqual(key(Self.space, .keyDown), .passThrough)
    }

    func testSpaceAfterTheWindowTypesASpace() {
        now += 0.6
        XCTAssertEqual(key(Self.space, .keyDown), .passThrough)
        XCTAssertEqual(takeEffects(), [.clickEchoEnded])
    }

    func testReleasingTheLayerKeepsTheEcho() {
        XCTAssertEqual(flags([]), .passThrough)
        XCTAssertEqual(key(Self.space, .keyDown), .consume)
    }

    func testUserMouseInputEndsTheEchoButOwnClicksDoNot() {
        router.noteMouse(MouseInput(isSynthetic: true))
        XCTAssertNotNil(router.clickEcho, "Mouseless's own click is output, not input")

        router.noteMouse(MouseInput(isSynthetic: false))

        XCTAssertNil(router.clickEcho)
        XCTAssertEqual(takeEffects(), [.clickEchoEnded])
    }

    func testStopForgetsTheEcho() {
        router.stop()
        router.start()
        XCTAssertEqual(key(Self.space, .keyDown), .passThrough)
    }

    // MARK: - Private

    private static let space: UInt16 = 0x31
    private static let letter: UInt16 = 0x00

    private var router = InputRouter()
    private var now: CFTimeInterval = 10

    @discardableResult
    private func key(_ keyCode: UInt16, _ kind: KeyInput.Kind) -> RoutingDecision {
        router.route(KeyInput(kind: kind, keyCode: keyCode, flags: []), now: now) { false }
    }

    private func flags(_ flags: CGEventFlags) -> RoutingDecision {
        router.route(KeyInput(kind: .flagsChanged, keyCode: 0x3D, flags: flags), now: now) { false }
    }

    private func takeEffects() -> [InputEffect] {
        defer { router.outbox.removeAll() }
        return router.outbox.map(\.effect)
    }
}
