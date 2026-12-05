import AppKit
import QuartzCore

// MARK: - FrameTick

nonisolated struct FrameTick: Equatable, Sendable {
    /// Host time (`CACurrentMediaTime` base) of the vsync that fired this callback.
    let timestamp: CFTimeInterval
    /// Host time at which this frame's pixels appear; positions are produced for this instant.
    let targetTimestamp: CFTimeInterval
}

// MARK: - FrameDriving

/// Display-synchronized clock for continuous movement and scrolling. Runs only while it has a reason to: started on
/// the first held motion key, stopped when the last one is released — zero wakeups when idle.
protocol FrameDriving: AnyObject {
    var onFrame: ((FrameTick) -> Void)? { get set }
    var isRunning: Bool { get }
    /// The display whose refresh drives the frames.
    var displayID: CGDirectDisplayID? { get }
    /// Starts, or moves an active clock to another display (the pointer crossed displays: follow its refresh rate).
    func start(on displayID: CGDirectDisplayID?)
    func stop()
}

// MARK: - DisplayLinkFrameDriver

/// `NSScreen.displayLink(target:selector:)` (macOS 14+) on the display under the pointer. A screen link fires at that
/// display's refresh (60/120 Hz, ProMotion), keeps running while Mouseless has no visible window (a window or view
/// link would pause), and is added in `.common` mode so frames continue during menu tracking.
final class DisplayLinkFrameDriver: FrameDriving {
    // MARK: - Lifecycle

    init(screens: @escaping () -> [NSScreen] = { NSScreen.screens }) {
        self.screens = screens
    }

    // MARK: - Internal

    var onFrame: ((FrameTick) -> Void)?
    private(set) var displayID: CGDirectDisplayID?

    var isRunning: Bool {
        link != nil
    }

    func start(on displayID: CGDirectDisplayID?) {
        guard link == nil || displayID != self.displayID else {
            return
        }
        stop()
        let candidates = screens()
        guard let screen = candidates.first(where: { $0.displayID == displayID }) ?? candidates.first else {
            // No display (clamshell transition): nothing to move on. The next key press retries.
            return
        }
        let link = screen.displayLink(target: target, selector: #selector(LinkTarget.frame(_:)))
        let maximum = Float(screen.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
        self.displayID = screen.displayID
    }

    func stop() {
        link?.invalidate()
        link = nil
        displayID = nil
    }

    // MARK: - Private

    /// The link retains its target; a separate object keeps that retain away from the driver's owner.
    private final class LinkTarget: NSObject {
        weak var driver: DisplayLinkFrameDriver?

        @objc
        func frame(_ link: CADisplayLink) {
            guard let driver else {
                // Owner released without `stop()`: never leave a link ticking in the background.
                link.invalidate()
                return
            }
            driver.onFrame?(FrameTick(timestamp: link.timestamp, targetTimestamp: link.targetTimestamp))
        }
    }

    private let screens: () -> [NSScreen]
    private var link: CADisplayLink?

    private lazy var target: LinkTarget = {
        let target = LinkTarget()
        target.driver = self
        return target
    }()
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
