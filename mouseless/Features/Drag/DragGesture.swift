import CoreGraphics

// MARK: - DragGesturePolicy

/// Timing and shape of a synthesized drag from one point to another, modelled on a person with a mouse. Every app
/// family tells a drag from a click by a different cue, so the gesture gives all of them:
/// - a hover on the source first (tracking areas, `:hover`, web `mouseenter`),
/// - a short press-and-hold before moving (long-press recognizers, Finder's icon pickup),
/// - a lift past the drag threshold (AppKit ≈ 3 pt, Chromium 4–5 px) in a few small steps,
/// - a continuous eased path, one `leftMouseDragged` per display frame (`draggingUpdated`, HTML `dragover`, list
///   insertion indicators all need intermediate motion; one jump drops nowhere),
/// - a dwell on the target with a settle frame (drop-target highlight), then the release.
nonisolated struct DragGesturePolicy: Equatable, Sendable {
    static let standard = DragGesturePolicy(
        hoverLead: 0.04,
        pressHold: 0.07,
        liftDistance: 8,
        liftDuration: 0.05,
        minimumTravel: 0.16,
        maximumTravel: 0.42,
        travelPerPoint: 0.000150,
        dropDwell: 0.1
    )

    /// Pointer rests on the source before the press (seconds).
    var hoverLead: CFTimeInterval
    /// Button held still before the first motion.
    var pressHold: CFTimeInterval
    /// First motion, toward the target, beyond every common drag threshold (points).
    var liftDistance: CGFloat
    var liftDuration: CFTimeInterval
    /// Source → target travel: `minimumTravel + distance × travelPerPoint`, capped at `maximumTravel`.
    var minimumTravel: CFTimeInterval
    var maximumTravel: CFTimeInterval
    var travelPerPoint: CFTimeInterval
    /// Button held on the target before the release.
    var dropDwell: CFTimeInterval

    func travelDuration(distance: CGFloat) -> CFTimeInterval {
        min(maximumTravel, minimumTravel + CFTimeInterval(distance) * travelPerPoint)
    }
}

// MARK: - DragGestureOutput

nonisolated enum DragGestureOutput: Equatable, Sendable {
    case press(GlobalPoint)
    case drag(GlobalPoint)
    case release(GlobalPoint)
}

// MARK: - DragGesturePlayer

/// Pure, display-clock-driven drag gesture: feed it frame times, post what it returns. Each phase starts on the frame
/// that ends the previous one, so a stalled main thread stretches the gesture but never merges press, lift and release
/// into one instant. Position is a function of elapsed time (frame-rate independent, ADR 0009).
nonisolated struct DragGesturePlayer: Equatable, Sendable {
    // MARK: - Lifecycle

    init(source: GlobalPoint, target: GlobalPoint, policy: DragGesturePolicy = .standard) {
        self.source = source
        self.target = target
        self.policy = policy
        let dx = target.x - source.x
        let dy = target.y - source.y
        let distance = (dx * dx + dy * dy).squareRoot()
        let direction = distance > 0.5 ? CGVector(dx: dx / distance, dy: dy / distance) : CGVector(dx: 1, dy: 0)
        lift = source.offset(by: CGVector(
            dx: direction.dx * policy.liftDistance,
            dy: direction.dy * policy.liftDistance
        ))
        travel = policy.travelDuration(distance: distance)
    }

    // MARK: - Internal

    enum Phase: Equatable, Sendable {
        case idle
        case hovering(since: CFTimeInterval)
        case holding(since: CFTimeInterval)
        case moving(since: CFTimeInterval)
        case dwelling(since: CFTimeInterval)
        case releasing
        case finished
    }

    let source: GlobalPoint
    let target: GlobalPoint
    private(set) var phase: Phase = .idle

    var isFinished: Bool {
        phase == .finished
    }

    /// True once the press went out and until the release did: the button is down.
    var isPressed: Bool {
        switch phase {
        case .holding,
             .moving,
             .dwelling,
             .releasing: true
        case .idle,
             .hovering,
             .finished: false
        }
    }

    /// Events for the frame presented at `time`. The first call starts the hover.
    mutating func advance(to time: CFTimeInterval) -> [DragGestureOutput] {
        switch phase {
        case .idle:
            phase = .hovering(since: time)
            return []
        case let .hovering(since):
            guard time - since >= policy.hoverLead else {
                return []
            }
            phase = .holding(since: time)
            return [.press(source)]
        case let .holding(since):
            guard time - since >= policy.pressHold else {
                return []
            }
            phase = .moving(since: time)
            return []
        case let .moving(since):
            return move(elapsed: time - since, now: time)
        case let .dwelling(since):
            guard time - since >= policy.dropDwell else {
                return []
            }
            phase = .releasing
            return [.drag(target)] // settle frame: the drop target sees the pointer at rest before the release
        case .releasing:
            phase = .finished
            return [.release(target)]
        case .finished:
            return []
        }
    }

    /// Where the pointer is on the move path `elapsed` seconds after the lift began.
    func position(elapsed: CFTimeInterval) -> GlobalPoint {
        if elapsed < policy.liftDuration {
            return interpolate(source, lift, fraction: max(0, elapsed / policy.liftDuration))
        }
        let progress = min(1, (elapsed - policy.liftDuration) / travel)
        return interpolate(lift, target, fraction: Self.easeInOut(progress))
    }

    // MARK: - Private

    private let policy: DragGesturePolicy
    private let lift: GlobalPoint
    private let travel: CFTimeInterval
    private var lastPosted: GlobalPoint?

    /// Smoothstep-style cubic: starts and lands gently, like a hand placing an object.
    private static func easeInOut(_ value: CFTimeInterval) -> CGFloat {
        let clamped = min(1, max(0, value))
        let eased = clamped < 0.5 ? 4 * clamped * clamped * clamped : 1 - pow(-2 * clamped + 2, 3) / 2
        return CGFloat(eased)
    }

    private mutating func move(elapsed: CFTimeInterval, now: CFTimeInterval) -> [DragGestureOutput] {
        let arrived = elapsed >= policy.liftDuration + travel
        let point = arrived ? target : position(elapsed: elapsed)
        if arrived {
            phase = .dwelling(since: now)
        }
        guard point != lastPosted else {
            return []
        }
        lastPosted = point
        return [.drag(point)]
    }

    private func interpolate(_ from: GlobalPoint, _ to: GlobalPoint, fraction: CGFloat) -> GlobalPoint {
        GlobalPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
    }
}
