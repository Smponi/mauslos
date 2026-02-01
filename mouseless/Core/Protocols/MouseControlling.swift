//
//  MouseControlling.swift
//  mouseless
//
//  Protocol for mouse control abstraction
//

import CoreGraphics

protocol MouseControlling: AnyObject {
    var currentPosition: CGPoint { get }
    func moveTo(_ point: CGPoint)
    func move(vector: CGVector, speedMultiplier: CGFloat)
    func click(modifiers: CGEventFlags)
    func rightClick(modifiers: CGEventFlags)
    func doubleClick(modifiers: CGEventFlags)
    func toggleDrag(modifiers: CGEventFlags)
    func scroll(vector: CGVector)
    func scrollAt(vector: CGVector, location: CGPoint)
    func scrollBurstAt(dy: Int32, location: CGPoint)
    func performClick(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)
    func stopScrolling()
    func invalidatePositionCache()
}
