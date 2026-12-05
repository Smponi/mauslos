import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - ActivationGestureDetectorTests

@MainActor
final class ActivationGestureDetectorTests: XCTestCase {
    func testQuickTapFires() {
        var detector = ActivationGestureDetector()
        XCTAssertFalse(detector.handle(.engaged, at: 10.0))
        XCTAssertTrue(detector.handle(.released, at: 10.15))
        XCTAssertNil(detector.armedAt)
    }

    func testHoldLongerThanThresholdDoesNotFire() {
        var detector = ActivationGestureDetector()
        detector.tapThreshold = 0.2
        _ = detector.handle(.engaged, at: 1.0)
        XCTAssertFalse(detector.handle(.released, at: 1.21))
    }

    func testThresholdIsInclusive() {
        var detector = ActivationGestureDetector()
        detector.tapThreshold = 0.25
        _ = detector.handle(.engaged, at: 2.0)
        XCTAssertTrue(detector.handle(.released, at: 2.25))
    }

    func testInterruptionCancels() {
        // Other key, mouse click/scroll, key repeat, foreign modifier and tap re-enable all arrive as `.interrupted`
        // (or `reset()`); the router tests cover the mapping.
        var detector = ActivationGestureDetector()
        _ = detector.handle(.engaged, at: 0)
        _ = detector.handle(.interrupted, at: 0.05)
        XCTAssertFalse(detector.handle(.released, at: 0.1))

        _ = detector.handle(.engaged, at: 1)
        detector.reset()
        XCTAssertFalse(detector.handle(.released, at: 1.05))
    }

    func testReleaseWithoutEngagementNeverFires() {
        var detector = ActivationGestureDetector()
        XCTAssertFalse(detector.handle(.released, at: 0))
        XCTAssertFalse(detector.handle(.releasing, at: 0.01))
        XCTAssertFalse(detector.handle(.released, at: 0.02))
    }

    func testMultiKeyTapKeepsFirstEngagementTime() {
        var detector = ActivationGestureDetector()
        detector.tapThreshold = 0.2
        _ = detector.handle(.engaged, at: 0) // ⌃⌥ down
        _ = detector.handle(.releasing, at: 0.08) // ⌥ up, ⌃ still down
        _ = detector.handle(.engaged, at: 0.1) // ⌥ down again
        XCTAssertFalse(detector.handle(.released, at: 0.25), "measured from the first engagement")
    }

    func testClockGoingBackwardsDoesNotFire() {
        var detector = ActivationGestureDetector()
        _ = detector.handle(.engaged, at: 5)
        XCTAssertFalse(detector.handle(.released, at: 4))
    }

    func testClassification() {
        let rightOption = ActivationModifierSet.default
        XCTAssertEqual(ActivationGestureDetector.classify(TestFlags.rightOption, activation: rightOption), .engaged)
        XCTAssertEqual(ActivationGestureDetector.classify([], activation: rightOption), .released)
        XCTAssertEqual(ActivationGestureDetector.classify(TestFlags.capsLock, activation: rightOption), .released)
        XCTAssertEqual(ActivationGestureDetector.classify(TestFlags.leftOption, activation: rightOption), .interrupted)
        XCTAssertEqual(
            ActivationGestureDetector.classify([TestFlags.rightOption, TestFlags.leftShift], activation: rightOption),
            .interrupted,
            "⇧ is tolerated in the layer but a tap means only the activation keys"
        )
        let controlOption = ActivationModifierSet(keys: [.control, .option])
        XCTAssertEqual(ActivationGestureDetector.classify(TestFlags.leftControl, activation: controlOption), .releasing)
    }

    func testKeyCodeSetPairsWithoutAllocation() {
        var set = KeyCodeSet()
        XCTAssertTrue(set.isEmpty)
        for keyCode: UInt16 in [0, 63, 64, 127, 128, 255] {
            set.insert(keyCode)
            XCTAssertTrue(set.contains(keyCode))
        }
        set.insert(256) // ignored
        XCTAssertFalse(set.contains(256))
        XCTAssertTrue(set.remove(64))
        XCTAssertFalse(set.remove(64))
        XCTAssertFalse(set.contains(64))
        set.removeAll()
        XCTAssertTrue(set.isEmpty)
    }
}
