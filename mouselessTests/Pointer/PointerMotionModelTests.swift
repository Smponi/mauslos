import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - PointerMotionModelTests

@MainActor
final class PointerMotionModelTests: XCTestCase {
    // MARK: - Internal

    // MARK: Frame-rate independence

    func testSameDistancePerSecondAt60And120HzAndWithDroppedFrames() {
        let at60 = travel(intervals: Array(repeating: 1.0 / 60, count: 60))
        let at120 = travel(intervals: Array(repeating: 1.0 / 120, count: 120))
        // 120 Hz with every fifth frame dropped (double interval), same second of wall time.
        let dropped = (0..<100).map { $0 % 5 == 4 ? 2.0 / 120 : 1.0 / 120 }

        XCTAssertEqual(at60, at120, accuracy: 1e-6)
        XCTAssertEqual(travel(intervals: dropped), at120, accuracy: 1e-6)
        XCTAssertEqual(at120, defaultProfile.distance(afterHolding: 1), accuracy: 1e-6)
    }

    func testConstantSpeedWithoutAccelerationMatchesTheOldDefault() {
        let profile = PointerMotionProfile(cruiseSpeed: PointerSpeed.defaultValue, accelerates: false)

        let distance = travel(intervals: Array(repeating: 1.0 / 120, count: 120), profile: profile)

        XCTAssertEqual(distance, 1250, accuracy: 1e-6)
    }

    func testStallIsCappedInsteadOfJumping() {
        var model = PointerMotionModel(profile: defaultProfile)

        let step = model.step(direction: CGVector(dx: 1, dy: 0), precise: false, interval: 1.0)

        XCTAssertEqual(step.dx, defaultProfile.distance(afterHolding: PointerMotionModel.maximumFrameInterval))
        XCTAssertLessThan(step.dx, 30)
    }

    // MARK: Curve

    func testTapIsASmallStepAndLongHoldsCrossA5KPanelInUnderOneAndAHalfSeconds() throws {
        XCTAssertLessThanOrEqual(defaultProfile.distance(afterHolding: PointerMotionProfile.rampDelay), 60)
        XCTAssertGreaterThan(defaultProfile.distance(afterHolding: 1.5), 5120)
        let crossing = try XCTUnwrap(stride(from: 0.0, through: 3, by: 0.001).first {
            defaultProfile.distance(afterHolding: $0) >= 5120
        })
        XCTAssertLessThan(crossing, 1.5)
    }

    func testSpeedRampsMonotonicallyFromStartToMax() {
        let samples = stride(from: 0.0, through: 5, by: 0.05).map { defaultProfile.speed(afterHolding: $0) }

        XCTAssertEqual(samples.first, 500)
        XCTAssertEqual(samples.last ?? 0, 5000, accuracy: 1)
        XCTAssertEqual(samples, samples.sorted())
    }

    // MARK: Direction and precision

    func testDiagonalIsNotFasterThanStraight() {
        var straight = PointerMotionModel(profile: defaultProfile)
        var diagonal = PointerMotionModel(profile: defaultProfile)

        let one = straight.step(direction: CGVector(dx: 1, dy: 0), precise: false, interval: 0.01)
        let both = diagonal.step(direction: CGVector(dx: 1, dy: -1), precise: false, interval: 0.01)

        XCTAssertEqual(hypot(both.dx, both.dy), one.dx, accuracy: 1e-9)
        XCTAssertEqual(both.dx, -both.dy, accuracy: 1e-9)
    }

    func testOppositeKeysCancel() {
        var model = PointerMotionModel(profile: defaultProfile)

        XCTAssertEqual(model.step(direction: .zero, precise: false, interval: 0.01), .zero)
    }

    func testPrecisionMovesAboutOnePointPerFrameAt120HzAndRestartsTheRamp() {
        var model = PointerMotionModel(profile: defaultProfile)
        for _ in 0..<60 {
            _ = model.step(direction: CGVector(dx: 1, dy: 0), precise: false, interval: 1.0 / 120)
        }

        let precise = model.step(direction: CGVector(dx: 1, dy: 0), precise: true, interval: 1.0 / 120)
        let resumed = model.step(direction: CGVector(dx: 1, dy: 0), precise: false, interval: 1.0 / 120)

        XCTAssertEqual(precise.dx, 125.0 / 120, accuracy: 1e-9)
        XCTAssertEqual(resumed.dx, 500.0 / 120, accuracy: 1e-9, "releasing ⇧ resumes at the gentle start speed")
    }

    // MARK: Settings

    func testLegacyCursorSpeedConversion() {
        XCTAssertEqual(PointerSpeed.converted(fromLegacyCursorSpeed: 20), 1250)
        XCTAssertEqual(PointerSpeed.converted(fromLegacyCursorSpeed: 5), 312.5)
        XCTAssertEqual(PointerSpeed.converted(fromLegacyCursorSpeed: 50), PointerSpeed.range.upperBound)
    }

    // MARK: Scroll

    func testScrollPixelsAreFrameRateIndependentAndKeepSubPixelRemainders() {
        let profile = ScrollMotionProfile(speed: 625, accelerates: true, maxFactor: 3)

        let at60 = scroll(intervals: Array(repeating: 1.0 / 60, count: 120), profile: profile)
        let at120 = scroll(intervals: Array(repeating: 1.0 / 120, count: 240), profile: profile)

        XCTAssertEqual(Double(at60), profile.distance(afterHolding: 2), accuracy: 1)
        XCTAssertEqual(Double(at120), profile.distance(afterHolding: 2), accuracy: 1)
    }

    func testSlowScrollStillMovesInsteadOfRoundingToZero() {
        // 125 px/s at 120 Hz is ~1 px per frame: per-frame Int32 truncation alone would lose most of it.
        let profile = ScrollMotionProfile(speed: 125, accelerates: false, maxFactor: 1)

        XCTAssertEqual(scroll(intervals: Array(repeating: 1.0 / 120, count: 120), profile: profile), 125, accuracy: 1)
    }

    func testScrollKeepsTheLegacyScaleAndSign() {
        // scrollSpeed 5 = 10 px per 62.5-Hz tick = 625 px/s; positive direction stays positive (Paket 08).
        let settings = MockSettings()
        settings.scrollAcceleration = false
        var model = ScrollMotionModel(profile: ScrollMotionProfile(settings: settings))

        let delta = model.step(direction: CGVector(dx: 0, dy: 1), interval: 1.0 / 62.5)

        XCTAssertEqual(delta.dy, 10)
        XCTAssertEqual(delta.dx, 0)
    }

    // MARK: - Private

    private let defaultProfile = PointerMotionProfile(cruiseSpeed: PointerSpeed.defaultValue, accelerates: true)

    private func travel(intervals: [TimeInterval], profile: PointerMotionProfile? = nil) -> Double {
        var model = PointerMotionModel(profile: profile ?? defaultProfile)
        return intervals.reduce(0) { total, interval in
            total + model.step(direction: CGVector(dx: 1, dy: 0), precise: false, interval: interval).dx
        }
    }

    private func scroll(intervals: [TimeInterval], profile: ScrollMotionProfile) -> Int {
        var model = ScrollMotionModel(profile: profile)
        return intervals.reduce(0) { total, interval in
            total + Int(model.step(direction: CGVector(dx: 0, dy: 1), interval: interval).dy)
        }
    }
}
