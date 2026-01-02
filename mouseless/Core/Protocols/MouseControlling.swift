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
    func click()
    func rightClick()
    func doubleClick()
    func toggleDrag()
    func scroll(vector: CGVector)
}
