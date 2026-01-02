//
//  MouseController.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import CoreGraphics
import Cocoa

import CoreGraphics
import Cocoa

class MouseController: MouseControlling {
    static let shared = MouseController()
    
    private var isDragging = false
    
    // Berechnet aktuelle Mausposition
    var currentPosition: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
    
    // Neu: Vektor-basierte Bewegung
    func move(vector: CGVector, speedMultiplier: CGFloat = 1.0) {
        guard vector.dx != 0 || vector.dy != 0 else { return }
        
        let baseSpeed = UserSettings.shared.cursorSpeed
        let speed = baseSpeed * speedMultiplier
        
        // Pythagaros Normalisierung für diagonale Bewegung (damit schräg nicht schneller ist)
        // Einfachheitshalber hier linear:
        let dx = vector.dx * speed
        let dy = vector.dy * speed
        
        let current = currentPosition
        let newPos = CGPoint(x: current.x + dx, y: current.y + dy)
        moveTo(newPos)
    }
    
    func moveTo(_ point: CGPoint) {
        let clamped = clampToScreen(point)
        
        if isDragging {
            let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: clamped, mouseButton: .left)
            event?.post(tap: .cghidEventTap)
        } else {
            CGWarpMouseCursorPosition(clamped)
        }
    }
    
    // ... Rest (Click, Scroll etc.) bleibt gleich wie vorher ...
    // clampToScreen, click, rightClick etc. hier einfügen
    
    private func clampToScreen(_ point: CGPoint) -> CGPoint {
        guard let screen = NSScreen.main else { return point }
        let frame = screen.frame
        return CGPoint(x: max(0, min(point.x, frame.width - 1)), y: max(0, min(point.y, frame.height - 1)))
    }
    
    func click() {
        let pos = currentPosition
        postMouseEvent(type: .leftMouseDown, at: pos); postMouseEvent(type: .leftMouseUp, at: pos,button: .left)
    }
    func rightClick() {
        let pos = currentPosition
        postMouseEvent(type: .rightMouseDown, at: pos, button: .right); postMouseEvent(type: .rightMouseUp, at: pos, button: .right)
    }
    func doubleClick() {
        let pos = currentPosition
        // Simplifizierte Double Click Logik
        let src = CGEventSource(stateID: .hidSystemState)
        let ev1 = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: pos, mouseButton: .left)
        ev1?.setIntegerValueField(.mouseEventClickState, value: 1); ev1?.post(tap: .cghidEventTap)
        let ev2 = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pos, mouseButton: .left)
        ev2?.setIntegerValueField(.mouseEventClickState, value: 1); ev2?.post(tap: .cghidEventTap)
        
        let ev3 = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: pos, mouseButton: .left)
        ev3?.setIntegerValueField(.mouseEventClickState, value: 2); ev3?.post(tap: .cghidEventTap)
        let ev4 = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pos, mouseButton: .left)
        ev4?.setIntegerValueField(.mouseEventClickState, value: 2); ev4?.post(tap: .cghidEventTap)
    }
    func toggleDrag() {
        if isDragging { postMouseEvent(type: .leftMouseUp, at: currentPosition); isDragging = false }
        else { isDragging = true; postMouseEvent(type: .leftMouseDown, at: currentPosition) }
    }
    func scroll(vector: CGVector) {
        let scrollSpeed: Int32 = 5
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: Int32(vector.dy) * scrollSpeed, wheel2: Int32(vector.dx) * scrollSpeed, wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }
    private func postMouseEvent(type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
    }
}
