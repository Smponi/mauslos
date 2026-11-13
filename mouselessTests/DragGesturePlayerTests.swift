import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - DragGesturePlayerTests

final class DragGesturePlayerTests: XCTestCase {
    // MARK: - Internal

    func testGestureHoversPressesHoldsLiftsTravelsDwellsAndReleases() {
        var player = DragGesturePlayer(source: source, target: target)
        let outputs = play(&player, frameRate: 120)

        XCTAssertEqual(outputs.first, .press(source))
        XCTAssertEqual(outputs.last, .release(target))
        XCTAssertEqual(outputs.count(where: \.isPress), 1)
        XCTAssertEqual(outputs.count(where: \.isRelease), 1)
        XCTAssertEqual(Array(outputs.suffix(3)), [.drag(target), .drag(target), .release(target)])
        XCTAssertTrue(player.isFinished)
        XCTAssertFalse(player.isPressed)
    }

    func testFirstMotionLiftsPastTheDragThresholdTowardTheTarget() {
        let policy = DragGesturePolicy.standard
        let player = DragGesturePlayer(source: source, target: target, policy: policy)

        let lift = player.position(elapsed: policy.liftDuration)

        XCTAssertEqual(lift.distanceSquared(to: source).squareRoot(), policy.liftDistance, accuracy: 0.001)
        XCTAssertLessThan(lift.distanceSquared(to: target), source.distanceSquared(to: target))
    }

    func testPathIsFrameRateIndependent() {
        var slow = DragGesturePlayer(source: source, target: target)
        var fast = DragGesturePlayer(source: source, target: target)

        let at60 = play(&slow, frameRate: 60)
        let at120 = play(&fast, frameRate: 120)

        XCTAssertGreaterThan(dragCount(at120), dragCount(at60), "more frames, finer path")
        XCTAssertEqual(slow.position(elapsed: 0.2), fast.position(elapsed: 0.2), "same place at the same time")
        XCTAssertEqual(at60.last, at120.last)
    }

    func testStalledFramesNeverMergePressMoveAndRelease() {
        var player = DragGesturePlayer(source: source, target: target)
        var perFrame: [[DragGestureOutput]] = []
        var time: CFTimeInterval = 0
        // 2-second stalls: every phase is overdue on each frame.
        while !player.isFinished, perFrame.count < 50 {
            perFrame.append(player.advance(to: time))
            time += 2
        }

        XCTAssertTrue(player.isFinished)
        XCTAssertTrue(perFrame.allSatisfy { $0.count <= 1 }, "at most one event per frame")
        let flat = perFrame.flatMap(\.self)
        XCTAssertEqual(flat.first, .press(source))
        XCTAssertEqual(flat.last, .release(target))
        XCTAssertTrue(flat.contains(.drag(target)))
    }

    func testZeroDistanceStillLiftsAndReturns() {
        var player = DragGesturePlayer(source: source, target: source)

        let outputs = play(&player, frameRate: 120)

        XCTAssertEqual(outputs.first, .press(source))
        XCTAssertEqual(outputs.last, .release(source))
        XCTAssertGreaterThan(dragCount(outputs), 2, "a lift crosses the drag threshold even in place")
    }

    func testTravelTimeGrowsWithDistanceWithinBounds() {
        let policy = DragGesturePolicy.standard

        XCTAssertEqual(policy.travelDuration(distance: 0), policy.minimumTravel)
        XCTAssertGreaterThan(policy.travelDuration(distance: 800), policy.travelDuration(distance: 100))
        XCTAssertEqual(policy.travelDuration(distance: 100_000), policy.maximumTravel)
    }

    // MARK: - Private

    private let source = GlobalPoint(x: 100, y: 100)
    private let target = GlobalPoint(x: 700, y: 500)

    private func play(_ player: inout DragGesturePlayer, frameRate: Double) -> [DragGestureOutput] {
        var outputs: [DragGestureOutput] = []
        var time: CFTimeInterval = 10
        for _ in 0..<1000 where !player.isFinished {
            outputs += player.advance(to: time)
            time += 1 / frameRate
        }
        return outputs
    }

    private func dragCount(_ outputs: [DragGestureOutput]) -> Int {
        outputs.count(where: \.isDrag)
    }
}

extension DragGestureOutput {
    fileprivate var isPress: Bool {
        if case .press = self {
            return true
        }
        return false
    }

    fileprivate var isDrag: Bool {
        if case .drag = self {
            return true
        }
        return false
    }

    fileprivate var isRelease: Bool {
        if case .release = self {
            return true
        }
        return false
    }
}
