//
//  MouseController.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import CoreGraphics
import Cocoa

class MouseController {
    static let shared = MouseController()
    
    private let normalSpeed: CGFloat = 20
    private let fastSpeed: CGFloat = 80
    private let scrollAmount: Int32 = 40
    
    private var isDragging = false
    
    // MARK: - Cursor Position
    
    var currentPosition: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
    
    // MARK: - Movement
    
    func move(direction: KeyBindings.Action) {
        let speed: CGFloat
        let dx: CGFloat
        let dy: CGFloat
        
        switch direction {
        case .moveUp:
            (dx, dy, speed) = (0, -1, normalSpeed)
        case .moveDown:
            (dx, dy, speed) = (0, 1, normalSpeed)
        case .moveLeft:
            (dx, dy, speed) = (-1, 0, normalSpeed)
        case .moveRight:
            (dx, dy, speed) = (1, 0, normalSpeed)
        case .moveUpFast:
            (dx, dy, speed) = (0, -1, fastSpeed)
        case .moveDownFast:
            (dx, dy, speed) = (0, 1, fastSpeed)
        case .moveLeftFast:
            (dx, dy, speed) = (-1, 0, fastSpeed)
        case .moveRightFast:
            (dx, dy, speed) = (1, 0, fastSpeed)
        default:
            return
        }
        
        let current = currentPosition
        let newPos = CGPoint(
            x: current.x + dx * speed,
            y: current.y + dy * speed
        )
        
        moveTo(newPos)
    }
    
    func moveTo(_ point: CGPoint) {
        let clamped = clampToScreen(point)
        
        if isDragging {
            // Drag-Move Event
            let event = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDragged,
                mouseCursorPosition: clamped,
                mouseButton: .left
            )
            event?.post(tap: .cghidEventTap)
        } else {
            CGWarpMouseCursorPosition(clamped)
        }
    }
    
    private func clampToScreen(_ point: CGPoint) -> CGPoint {
        guard let screen = NSScreen.main else { return point }
        let frame = screen.frame
        
        return CGPoint(
            x: max(0, min(point.x, frame.width - 1)),
            y: max(0, min(point.y, frame.height - 1))
        )
    }
    
    // MARK: - Clicks
    
    func click() {
        let pos = currentPosition
        postMouseEvent(type: .leftMouseDown, at: pos)
        postMouseEvent(type: .leftMouseUp, at: pos)
    }
    
    func rightClick() {
        let pos = currentPosition
        postMouseEvent(type: .rightMouseDown, at: pos, button: .right)
        postMouseEvent(type: .rightMouseUp, at: pos, button: .right)
    }
    
    func doubleClick() {
        let pos = currentPosition
        
        for clickCount in [1, 2] {
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: pos,
                mouseButton: .left
            )
            down?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
            down?.post(tap: .cghidEventTap)
            
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: pos,
                mouseButton: .left
            )
            up?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
            up?.post(tap: .cghidEventTap)
        }
    }
    
    // MARK: - Drag
    
    func toggleDrag() {
        if isDragging {
            endDrag()
        } else {
            startDrag()
        }
    }
    
    private func startDrag() {
        isDragging = true
        postMouseEvent(type: .leftMouseDown, at: currentPosition)
    }
    
    private func endDrag() {
        postMouseEvent(type: .leftMouseUp, at: currentPosition)
        isDragging = false
    }
    
    // MARK: - Scroll
    
    func scroll(direction: KeyBindings.Action) {
        let (deltaY, deltaX): (Int32, Int32)
        
        switch direction {
        case .scrollUp:    (deltaY, deltaX) = (scrollAmount, 0)
        case .scrollDown:  (deltaY, deltaX) = (-scrollAmount, 0)
        case .scrollLeft:  (deltaY, deltaX) = (0, scrollAmount)
        case .scrollRight: (deltaY, deltaX) = (0, -scrollAmount)
        default: return
        }
        
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: deltaY,
            wheel2: deltaX,
            wheel3: 0
        )
        event?.post(tap: .cghidEventTap)
    }
    
    // MARK: - Helpers
    
    private func postMouseEvent(
        type: CGEventType,
        at point: CGPoint,
        button: CGMouseButton = .left
    ) {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: button
        )
        event?.post(tap: .cghidEventTap)
    }
}
