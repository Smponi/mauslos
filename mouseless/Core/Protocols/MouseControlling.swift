//
//  MouseControlling.swift
//  mouseless
//
//  Protocol for mouse control abstraction
//

import CoreGraphics

/// Pointer output. Every position is a `GlobalPoint` (top-left origin, see `GlobalGeometry.swift`); AppKit
/// coordinates cannot reach this protocol.
protocol MouseControlling: AnyObject {
    var currentPosition: GlobalPoint { get }
    /// Absolute target (hint, Grid cell, Action item); clamped onto the nearest display.
    func moveTo(_ point: GlobalPoint)
    func move(vector: CGVector, speedMultiplier: CGFloat)
    func click(modifiers: CGEventFlags)
    func rightClick(modifiers: CGEventFlags)
    func doubleClick(modifiers: CGEventFlags)
    func scroll(vector: CGVector)
    func scrollAt(vector: CGVector, location: GlobalPoint)
    func scrollBurstAt(dy: Int32, location: GlobalPoint)
    func performClick(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)
    func stopScrolling()
    func invalidatePositionCache()
}
