import CoreGraphics
import Foundation

// MARK: - PointerMotionProfile

/// Speed curve for keyboard pointer movement, in points per second (ADR 0009).
///
/// A hardware mouse gets precision and reach from macOS pointer acceleration: gain grows with hand speed. Keys have no
/// speed, only hold time, so hold time is the proxy — like macOS Mouse Keys and like Mouseless's scroll ramp:
/// 1. `rampDelay` at `startSpeed`: a tap is always a small, predictable step.
/// 2. Then a first-order approach to `maxSpeed` with time constant `rampTimeConstant`: smooth, no overshoot, bounded.
///
/// Defaults with the default `cruiseSpeed` (1 250 pt/s, the old 20 pt × 62.5 Hz): 500 → 5 000 pt/s; a tap moves
/// ≤ 60 pt, half a second ≈ 860 pt, 5 120 pt (a 5K panel at 1:1) in ≈ 1.48 s. Precision (⇧) is a constant 125 pt/s,
/// ≈ 1 pt per frame at 120 Hz — every point is reachable.
nonisolated struct PointerMotionProfile: Equatable, Sendable {
    // MARK: - Lifecycle

    init(cruiseSpeed: Double, accelerates: Bool) {
        self.cruiseSpeed = max(cruiseSpeed, 1)
        self.accelerates = accelerates
    }

    // MARK: - Internal

    /// Ramp start relative to `cruiseSpeed`. Below the old constant speed, so short holds are more precise than before.
    static let startFactor = 0.4
    /// Ramp ceiling relative to `cruiseSpeed`.
    static let maxFactor = 4.0
    /// Precision speed relative to `cruiseSpeed`; ¼ of the ramp start.
    static let precisionFactor = 0.1
    /// Shorter than a deliberate hold, longer than a tap.
    static let rampDelay: TimeInterval = 0.12
    static let rampTimeConstant: TimeInterval = 0.4

    /// The user's "Pointer speed" setting.
    let cruiseSpeed: Double
    let accelerates: Bool

    var startSpeed: Double {
        accelerates ? cruiseSpeed * Self.startFactor : cruiseSpeed
    }

    var maxSpeed: Double {
        accelerates ? cruiseSpeed * Self.maxFactor : cruiseSpeed
    }

    var precisionSpeed: Double {
        cruiseSpeed * Self.precisionFactor
    }

    func speed(afterHolding time: TimeInterval) -> Double {
        guard accelerates, time > Self.rampDelay else {
            return startSpeed
        }
        let ramp = time - Self.rampDelay
        return maxSpeed - (maxSpeed - startSpeed) * exp(-ramp / Self.rampTimeConstant)
    }

    /// Exact integral of `speed` over `0…time`. Frames advance by `distance(t + dt) − distance(t)`, so the sum over any
    /// frame sequence telescopes to `distance(total)`: the same path at 60 Hz, 120 Hz or with dropped frames.
    func distance(afterHolding time: TimeInterval) -> Double {
        let time = max(time, 0)
        guard accelerates, time > Self.rampDelay else {
            return startSpeed * time
        }
        let ramp = time - Self.rampDelay
        let tau = Self.rampTimeConstant
        return startSpeed * Self.rampDelay + maxSpeed * ramp - (maxSpeed - startSpeed) * tau * (1 - exp(-ramp / tau))
    }
}

// MARK: - PointerSpeed

/// The "Pointer speed" setting: `PointerMotionProfile.cruiseSpeed` in points per second.
nonisolated enum PointerSpeed {
    /// The old default (20 pt per 16-ms tick ≈ 1 250 pt/s), so a long hold with acceleration off feels the same.
    static let defaultValue = 1250.0
    /// The old slider (5…50 pt/tick) maps to 312…3 125 pt/s.
    static let range = 300.0...3000.0
    /// Nominal rate of the pre-0009 `DispatchSourceTimer` (16 ms).
    static let legacyTicksPerSecond = 62.5

    /// Settings migration v3: points per tick → points per second, clamped into the slider range.
    static func converted(fromLegacyCursorSpeed pointsPerTick: Double) -> Double {
        min(max(pointsPerTick * legacyTicksPerSecond, range.lowerBound), range.upperBound)
    }
}

// MARK: - PointerMotionModel

/// Per-hold state of keyboard pointer movement. Pure; the frame clock lives in `EventTapManager+Motion`.
nonisolated struct PointerMotionModel {
    /// A frame interval longer than this is a stall (app busy, display asleep), not motion time: cap it so the pointer
    /// never jumps after a hiccup. 50 ms still covers 20 Hz and every dropped-frame pattern above it.
    static let maximumFrameInterval: TimeInterval = 0.05

    let profile: PointerMotionProfile
    private(set) var holdTime: TimeInterval = 0

    mutating func reset() {
        holdTime = 0
    }

    /// Displacement in points for one frame. `direction` is the sum of the held keys' unit vectors; it is normalized,
    /// so diagonals are not √2 faster. Opposite keys cancel (no motion; the ramp keeps its time). While `precise`
    /// (⇧ held) the speed is constant and the ramp restarts, so releasing ⇧ resumes gently instead of at full speed.
    mutating func step(direction: CGVector, precise: Bool, interval: TimeInterval) -> CGVector {
        let interval = min(max(interval, 0), Self.maximumFrameInterval)
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else {
            return .zero
        }
        let distance: Double
        if precise {
            holdTime = 0
            distance = profile.precisionSpeed * interval
        } else {
            distance = profile.distance(afterHolding: holdTime + interval) - profile.distance(afterHolding: holdTime)
            holdTime += interval
        }
        return CGVector(dx: direction.dx / length * distance, dy: direction.dy / length * distance)
    }
}

// MARK: - ScrollMotionProfile

/// Scroll speed curve in pixels per second. The pre-0009 curve, converted from 62.5-Hz ticks to time: `speed` px/s
/// for 0.3 s, then `1 + (1 − e^(−1.5 t))(maxFactor − 1)` × `speed`. Signs and directions are untouched
/// (docs/architecture/scroll-mode.md).
nonisolated struct ScrollMotionProfile: Equatable, Sendable {
    // MARK: - Lifecycle

    init(speed: Double, accelerates: Bool, maxFactor: Double) {
        self.speed = max(speed, 0)
        self.accelerates = accelerates
        self.maxFactor = max(maxFactor, 1)
    }

    // MARK: - Internal

    /// The old timer's nominal rate; `scrollSpeed × 2` px per tick at this rate defines the scale.
    static let legacyTicksPerSecond = 62.5
    static let rampDelay: TimeInterval = 0.3
    static let rampRate = 1.5

    let speed: Double
    let accelerates: Bool
    let maxFactor: Double

    /// Exact integral of the speed over `0…time` (see `PointerMotionProfile.distance`).
    func distance(afterHolding time: TimeInterval) -> Double {
        let time = max(time, 0)
        guard accelerates, time > Self.rampDelay else {
            return speed * time
        }
        let ramp = time - Self.rampDelay
        let rampIntegral = ramp - (1 - exp(-Self.rampRate * ramp)) / Self.rampRate
        return speed * (time + (maxFactor - 1) * rampIntegral)
    }
}

// MARK: - ScrollMotionModel

/// Per-hold scroll state: ramp time plus a sub-pixel remainder per axis, so slow speeds and high frame rates still
/// add up to whole-pixel `Int32` deltas instead of rounding to zero.
nonisolated struct ScrollMotionModel {
    // MARK: - Lifecycle

    init(profile: ScrollMotionProfile) {
        self.profile = profile
    }

    // MARK: - Internal

    let profile: ScrollMotionProfile
    private(set) var holdTime: TimeInterval = 0

    mutating func reset() {
        holdTime = 0
        remainder = .zero
    }

    /// Whole-pixel deltas for one frame. `direction` is the raw sum of held scroll vectors (not normalized: two axes
    /// scroll independently, as before).
    mutating func step(direction: CGVector, interval: TimeInterval) -> (dx: Int32, dy: Int32) {
        let interval = min(max(interval, 0), PointerMotionModel.maximumFrameInterval)
        guard direction.dx != 0 || direction.dy != 0 else {
            return (0, 0)
        }
        let distance = profile.distance(afterHolding: holdTime + interval) - profile.distance(afterHolding: holdTime)
        holdTime += interval
        remainder.dx += direction.dx * distance
        remainder.dy += direction.dy * distance
        let whole = (dx: remainder.dx.rounded(.towardZero), dy: remainder.dy.rounded(.towardZero))
        remainder.dx -= whole.dx
        remainder.dy -= whole.dy
        return (Int32(clamping: Int(whole.dx)), Int32(clamping: Int(whole.dy)))
    }

    // MARK: - Private

    private var remainder = CGVector.zero
}
