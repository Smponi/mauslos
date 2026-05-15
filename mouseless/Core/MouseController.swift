//
//  MouseController.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa
import CoreGraphics

// MARK: - MouseController

class MouseController: MouseControlling {
    // MARK: - Internal

    static let shared = MouseController()

    /// Returns current mouse position. Uses cache during movement sequences.
    var currentPosition: CGPoint {
        if _positionCacheValid {
            return _cachedPosition
        }
        let pos = CGEvent(source: nil)?.location ?? .zero
        _cachedPosition = pos
        _positionCacheValid = true
        return pos
    }

    /// Invalidate position cache when external cursor movement may have occurred
    func invalidatePositionCache() {
        _positionCacheValid = false
        intendedPosition = nil
    }

    // Neu: Vektor-basierte Bewegung
    func move(vector: CGVector, speedMultiplier: CGFloat = 1.0) {
        guard vector.dx != 0 || vector.dy != 0 else {
            return
        }

        let baseSpeed = UserSettings.shared.cursorSpeed
        let speed = baseSpeed * speedMultiplier

        // Pythagaros Normalisierung für diagonale Bewegung (damit schräg nicht schneller ist)
        // Einfachheitshalber hier linear:
        let dx = vector.dx * speed
        let dy = vector.dy * speed

        let current = intendedPosition ?? currentPosition
        let newPos = CGPoint(x: current.x + dx, y: current.y + dy)
        moveTo(newPos)
    }

    func moveTo(_ point: CGPoint) {
        intendedPosition = point
        let clamped = clampToScreen(point)

        // Sync cache with actual position after move
        _cachedPosition = clamped
        _positionCacheValid = true

        if isDragging {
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

        invalidationItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.invalidatePositionCache()
        }
        invalidationItem = item
        // in 2 sekunden
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: item)
    }

    func click(modifiers: CGEventFlags = []) {
        let pos = currentPosition
        postMouseEvent(type: .leftMouseDown, at: pos, modifiers: modifiers)
        postMouseEvent(type: .leftMouseUp, at: pos, button: .left, modifiers: modifiers)
    }

    func rightClick(modifiers: CGEventFlags = []) {
        let pos = currentPosition
        postMouseEvent(type: .rightMouseDown, at: pos, button: .right, modifiers: modifiers)
        postMouseEvent(type: .rightMouseUp, at: pos, button: .right, modifiers: modifiers)
    }

    func doubleClick(modifiers: CGEventFlags = []) {
        let pos = currentPosition
        guard let src = createCleanEventSource() else {
            return
        }

        let ev1 = CGEvent(
            mouseEventSource: src,
            mouseType: .leftMouseDown,
            mouseCursorPosition: pos,
            mouseButton: .left
        )
        ev1?.flags = modifiers
        ev1?.setIntegerValueField(.mouseEventClickState, value: 1)
        ev1?.post(tap: .cghidEventTap)

        let ev2 = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pos, mouseButton: .left)
        ev2?.flags = modifiers
        ev2?.setIntegerValueField(.mouseEventClickState, value: 1)
        ev2?.post(tap: .cghidEventTap)

        let ev3 = CGEvent(
            mouseEventSource: src,
            mouseType: .leftMouseDown,
            mouseCursorPosition: pos,
            mouseButton: .left
        )
        ev3?.flags = modifiers
        ev3?.setIntegerValueField(.mouseEventClickState, value: 2)
        ev3?.post(tap: .cghidEventTap)

        let ev4 = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pos, mouseButton: .left)
        ev4?.flags = modifiers
        ev4?.setIntegerValueField(.mouseEventClickState, value: 2)
        ev4?.post(tap: .cghidEventTap)
    }

    func toggleDrag(modifiers: CGEventFlags = []) {
        if isDragging {
            postMouseEvent(type: .leftMouseUp, at: currentPosition, modifiers: modifiers)
            isDragging = false
        } else {
            isDragging = true
            postMouseEvent(type: .leftMouseDown, at: currentPosition, modifiers: modifiers)
        }
    }

    // MARK: - Private

    private var isDragging = false
    private var scrollStartTime: CFTimeInterval = 0
    private var isScrolling = false
    private var intendedPosition: CGPoint?

    // Position caching for energy efficiency during continuous movement
    private var _cachedPosition: CGPoint = .zero
    private var _positionCacheValid = false

    /// Task to invalidate position
    private var invalidationItem: DispatchWorkItem?
}

// MARK: - MouseController + Clicks

extension MouseController {
    // MARK: - Generic Click Engine

    func performClick(
        button: MouseButton,
        clickType: ClickType,
        modifiers: CGEventFlags = []
    ) {
        switch clickType {
        case .single:
            performSingleClick(button: button, modifiers: modifiers)
        case .double:
            performDoubleClick(button: button, modifiers: modifiers)
        case .triple:
            performTripleClick(button: button, modifiers: modifiers)
        }
    }

    func scroll(vector: CGVector) {
        let ppf = computePixelsPerFrame()
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(vector.dy * ppf),
            wheel2: Int32(vector.dx * ppf),
            wheel3: 0
        )
        event?.post(tap: .cghidEventTap)
    }

    /// Scroll targeting a specific screen location (cursor stays put).
    /// Used by Scroll Mode to direct scroll events at a chosen scroll area.
    func scrollAt(vector: CGVector, location: CGPoint) {
        let ppf = computePixelsPerFrame()
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(vector.dy * ppf),
            wheel2: Int32(vector.dx * ppf),
            wheel3: 0
        )
        event?.location = location
        event?.post(tap: .cghidEventTap)
    }

    /// Single large scroll burst at a specific location (e.g. half-page jump, scroll-to-top/bottom).
    func scrollBurstAt(dy: Int32, location: CGPoint) {
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: dy,
            wheel2: 0,
            wheel3: 0
        )
        event?.location = location
        event?.post(tap: .cghidEventTap)
    }

    func stopScrolling() {
        isScrolling = false
        scrollStartTime = 0
    }

    // MARK: - Private

    /// Shared scroll speed calculation with acceleration ramp.
    /// Tracks scroll start time for smooth acceleration curve.
    private func computePixelsPerFrame() -> Double {
        let now = CACurrentMediaTime()

        if !isScrolling {
            scrollStartTime = now
            isScrolling = true
        }

        let duration = now - scrollStartTime

        // Base: scrollSpeed 1-20 maps to 2-40 pixels/frame
        var ppf = UserSettings.shared.scrollSpeed * 2.0

        // Exponential ramp after 0.3s hold
        if UserSettings.shared.scrollAcceleration && duration > 0.3 {
            let t = duration - 0.3
            let factor = min(
                UserSettings.shared.scrollAccelerationMax,
                1.0 + (1.0 - exp(-t * 1.5)) * (UserSettings.shared.scrollAccelerationMax - 1.0)
            )
            ppf *= factor
        }

        return ppf
    }

    private func createCleanEventSource() -> CGEventSource? {
        CGEventSource(stateID: .hidSystemState)
    }

    private func clampToScreen(_ point: CGPoint) -> CGPoint {
        ScreenGeometry.clampToClosestScreen(point)
    }

    private func performSingleClick(button: MouseButton, modifiers: CGEventFlags) {
        let pos = currentPosition
        let (downType, upType) = button.eventTypes
        let cgButton = button.cgButton

        guard let source = createCleanEventSource() else {
            return
        }

        guard let downEvent = CGEvent(
            mouseEventSource: source,
            mouseType: downType,
            mouseCursorPosition: pos,
            mouseButton: cgButton
        )
        else {
            return
        }

        if button == .button4 || button == .button5 {
            let buttonNumber = button == .button4 ? 3 : 4
            downEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
        }

        downEvent.flags = modifiers
        downEvent.post(tap: .cghidEventTap)

        guard let upEvent = CGEvent(
            mouseEventSource: source,
            mouseType: upType,
            mouseCursorPosition: pos,
            mouseButton: cgButton
        )
        else {
            return
        }

        if button == .button4 || button == .button5 {
            let buttonNumber = button == .button4 ? 3 : 4
            upEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
        }

        upEvent.flags = modifiers
        upEvent.post(tap: .cghidEventTap)
    }

    private func performDoubleClick(button: MouseButton, modifiers: CGEventFlags) {
        let pos = currentPosition
        let (downType, upType) = button.eventTypes
        let cgButton = button.cgButton
        guard let source = createCleanEventSource() else {
            return
        }

        for clickNum in 1...2 {
            let down = CGEvent(
                mouseEventSource: source,
                mouseType: downType,
                mouseCursorPosition: pos,
                mouseButton: cgButton
            )
            if button == .button4 || button == .button5 {
                let buttonNumber = button == .button4 ? 3 : 4
                down?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
            }
            down?.flags = modifiers
            down?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNum))
            down?.post(tap: .cghidEventTap)

            let up = CGEvent(
                mouseEventSource: source,
                mouseType: upType,
                mouseCursorPosition: pos,
                mouseButton: cgButton
            )
            if button == .button4 || button == .button5 {
                let buttonNumber = button == .button4 ? 3 : 4
                up?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
            }
            up?.flags = modifiers
            up?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNum))
            up?.post(tap: .cghidEventTap)
        }
    }

    private func performTripleClick(button: MouseButton, modifiers: CGEventFlags) {
        let pos = currentPosition
        let (downType, upType) = button.eventTypes
        let cgButton = button.cgButton
        guard let source = createCleanEventSource() else {
            return
        }

        for clickNum in 1...3 {
            let down = CGEvent(
                mouseEventSource: source,
                mouseType: downType,
                mouseCursorPosition: pos,
                mouseButton: cgButton
            )
            if button == .button4 || button == .button5 {
                let buttonNumber = button == .button4 ? 3 : 4
                down?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
            }
            down?.flags = modifiers
            down?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNum))
            down?.post(tap: .cghidEventTap)

            let up = CGEvent(
                mouseEventSource: source,
                mouseType: upType,
                mouseCursorPosition: pos,
                mouseButton: cgButton
            )
            if button == .button4 || button == .button5 {
                let buttonNumber = button == .button4 ? 3 : 4
                up?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
            }
            up?.flags = modifiers
            up?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNum))
            up?.post(tap: .cghidEventTap)
        }
    }

    private func postMouseEvent(
        type: CGEventType,
        at point: CGPoint,
        button: CGMouseButton = .left,
        modifiers: CGEventFlags = []
    ) {
        guard let source = createCleanEventSource(),
              let event = CGEvent(
                  mouseEventSource: source,
                  mouseType: type,
                  mouseCursorPosition: point,
                  mouseButton: button
              )
        else {
            return
        }

        event.flags = modifiers
        event.post(tap: .cghidEventTap)
    }
}
