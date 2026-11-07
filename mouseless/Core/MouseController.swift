//
//  MouseController.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import CoreGraphics
import QuartzCore

// MARK: - MouseController

/// Posts pointer moves, clicks and scrolls through a `MouseEventPosting` seam. Holds no settings: speeds and ramps
/// live in the motion models, which hand it finished displacements.
final class MouseController: MouseControlling {
    // MARK: - Lifecycle

    init(
        poster: any MouseEventPosting = SystemMouseEventPoster(),
        geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current },
        clock: @escaping () -> CFTimeInterval = CACurrentMediaTime
    ) {
        self.poster = poster
        self.geometry = geometry
        self.clock = clock
    }

    // MARK: - Internal

    static let shared = MouseController()

    /// How long a position Mouseless posted outranks the system's answer. Posted events are applied asynchronously,
    /// so reading the system cursor right after a post can return the old spot (a click there would jump back).
    /// Movement posts every frame and keeps it fresh; afterwards the user may have touched a real mouse.
    static let trackedPositionLifetime: CFTimeInterval = 0.25

    var currentPosition: GlobalPoint {
        if let tracked, clock() - tracked.time < Self.trackedPositionLifetime {
            return tracked.point
        }
        return poster.cursorLocation()
    }

    func invalidatePositionCache() {
        tracked = nil
    }

    func moveTo(_ point: GlobalPoint) {
        postMove(to: geometry().clamp(point))
    }

    func move(by delta: CGVector) {
        guard delta != .zero else {
            return
        }
        postMove(to: geometry().step(from: currentPosition, by: delta))
    }

    func adoptPosition(_ point: GlobalPoint) {
        tracked = (point, clock())
    }

    func click(_ click: MouseClick, at location: GlobalPoint?) {
        let point = location ?? currentPosition
        poster.post(click.events(at: point))
        tracked = (point, clock())
    }

    func scroll(dx: Int32, dy: Int32, at location: GlobalPoint?) {
        guard dx != 0 || dy != 0 else {
            return
        }
        poster.post(SyntheticScrollEvent(dx: dx, dy: dy, location: location))
    }

    func scrollBurstAt(dy: Int32, location: GlobalPoint) {
        poster.post(SyntheticScrollEvent(dx: 0, dy: dy, location: location))
    }

    // MARK: - Private

    private let poster: any MouseEventPosting
    private let geometry: () -> DisplayGeometry
    private let clock: () -> CFTimeInterval
    private var tracked: (point: GlobalPoint, time: CFTimeInterval)?

    /// A real `mouseMoved` (not a warp): hover, tooltips and web `mousemove` react, and no local-event suppression.
    private func postMove(to target: GlobalPoint) {
        let origin = currentPosition
        let move = SyntheticMouseEvent(
            type: .mouseMoved,
            location: target,
            delta: CGVector(dx: target.x - origin.x, dy: target.y - origin.y)
        )
        poster.post([move])
        tracked = (target, clock())
    }
}
