//
//  MouseControlling.swift
//  mouseless
//
//  Protocol for mouse control abstraction
//

import CoreGraphics

/// Pointer output. Every position is a `GlobalPoint` (top-left origin, see `GlobalGeometry.swift`); AppKit
/// coordinates cannot reach this protocol. Moves post real `mouseMoved` events, so hover and tooltips react.
protocol MouseControlling: AnyObject {
    var currentPosition: GlobalPoint { get }
    /// Absolute target (hint, Grid cell, Action item); clamped onto the nearest display.
    func moveTo(_ point: GlobalPoint)
    /// One relative step of keyboard movement, with display-edge rules (`DisplayGeometry.step`).
    func move(by delta: CGVector)
    /// Records a position another poster moved the pointer to (drag events from `InteractionSession`).
    func adoptPosition(_ point: GlobalPoint)
    /// The one click engine. `location` nil clicks where the pointer is.
    func click(_ click: MouseClick, at location: GlobalPoint?)
    /// Whole-pixel scroll deltas (from `ScrollMotionModel`); `location` nil scrolls under the pointer.
    func scroll(dx: Int32, dy: Int32, at location: GlobalPoint?)
    /// Single large scroll burst at a specific location (half-page jump, scroll-to-top/bottom).
    func scrollBurstAt(dy: Int32, location: GlobalPoint)
    /// Forget the tracked position; the next read asks the system (the user may have moved a real mouse).
    func invalidatePositionCache()
}
