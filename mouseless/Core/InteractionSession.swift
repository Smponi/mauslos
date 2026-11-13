import CoreGraphics

// MARK: - DragMouseEvent

/// Value sent to the stateless drag-event adapter.
struct DragMouseEvent: Equatable {
    enum Phase: Equatable {
        case down
        case dragged
        case up
    }

    let phase: Phase
    let point: GlobalPoint
    let modifiers: CGEventFlags
    /// Motion since the previous drag event (`mouseEventDeltaX/Y`); zero for down/up. Canvas apps, sliders and some
    /// custom views read deltas instead of locations.
    var delta: CGVector = .zero
}

// MARK: - DragEventPosting

/// Stateless seam for posting synthesized drag events. Implementations must not retain lifecycle state.
@MainActor
protocol DragEventPosting: AnyObject {
    @discardableResult
    func post(_ event: DragMouseEvent) -> Bool
}

// MARK: - SystemDragEventPoster

/// Production adapter from value events to global Core Graphics events.
@MainActor
final class SystemDragEventPoster: DragEventPosting {
    func post(_ event: DragMouseEvent) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let mouseEvent = CGEvent(
                  mouseEventSource: source,
                  mouseType: event.phase.cgEventType,
                  mouseCursorPosition: event.point.cgPoint,
                  mouseButton: .left
              )
        else {
            logError(.mouse, "Failed to create synthesized drag event")
            return false
        }

        mouseEvent.flags = event.modifiers
        // A hardware press reports click state 1 on down, every dragged frame and up; 0 reads as "no click" to
        // AppKit (`clickCount`), and some table and canvas views ignore such presses.
        mouseEvent.setIntegerValueField(.mouseEventClickState, value: 1)
        if event.delta != .zero {
            mouseEvent.setIntegerValueField(.mouseEventDeltaX, value: Int64(event.delta.dx.rounded()))
            mouseEvent.setIntegerValueField(.mouseEventDeltaY, value: Int64(event.delta.dy.rounded()))
        }
        MouselessEventMarker.mark(mouseEvent)
        mouseEvent.post(tap: .cghidEventTap)
        return true
    }
}

extension DragMouseEvent.Phase {
    fileprivate var cgEventType: CGEventType {
        switch self {
        case .down:
            .leftMouseDown
        case .dragged:
            .leftMouseDragged
        case .up:
            .leftMouseUp
        }
    }
}

// MARK: - InteractionSession

/// Main-actor owner of the complete synthesized drag lifecycle.
///
/// Invariants: at most one active drag; one successful down precedes all dragged/up events; state is discarded only
/// after a successful up. Repeated begin, end, and cleanup calls are harmless. A repeated begin is a no-op and
/// preserves the active session's original point and modifiers. Cleanup releases at the last successfully known point.
@MainActor
final class InteractionSession {
    // MARK: - Lifecycle

    convenience init() {
        self.init(eventPoster: SystemDragEventPoster())
    }

    init(eventPoster: any DragEventPosting) {
        self.eventPoster = eventPoster
    }

    // MARK: - Internal

    enum CleanupReason: String {
        case normalCompletion
        case cancellation
        case incompatibleModeChange
        case appDisabled
        case eventTapFailure
        case accessibilityPermissionRevoked
        case systemSleep
        case displayReconfiguration
        case appTermination
        case ownerDeinitialized
    }

    enum CleanupResult: Equatable {
        case inactive
        case released
        case releaseFailed
    }

    private(set) var isDragging = false

    /// Where the active drag pressed the button; nil while inactive.
    var origin: GlobalPoint? {
        state?.origin
    }

    /// Starts a drag if inactive. Returns whether a new down event was posted.
    @discardableResult
    func beginDrag(at point: GlobalPoint, modifiers: CGEventFlags) -> Bool {
        guard state == nil else {
            return false
        }
        let newState = DragState(origin: point, point: point, modifiers: modifiers)
        guard eventPoster.post(newState.event(phase: .down)) else {
            return false
        }
        state = newState
        isDragging = true
        return true
    }

    /// Posts a drag update using the modifiers captured by begin. Inactive sessions ignore updates.
    @discardableResult
    func updateDrag(to point: GlobalPoint) -> Bool {
        guard var state else {
            return false
        }
        let event = DragMouseEvent(
            phase: .dragged,
            point: point,
            modifiers: state.modifiers,
            delta: CGVector(dx: point.x - state.point.x, dy: point.y - state.point.y)
        )
        guard eventPoster.post(event) else {
            return false
        }
        state.point = point
        self.state = state
        return true
    }

    /// Ends an active drag at the supplied final point. State remains active if event creation fails, allowing retry.
    @discardableResult
    func endDrag(at point: GlobalPoint, modifiers: CGEventFlags) -> Bool {
        guard let active = state else {
            return false
        }
        let finalState = DragState(origin: active.origin, point: point, modifiers: modifiers)
        state = finalState
        guard eventPoster.post(finalState.event(phase: .up)) else {
            return false
        }
        state = nil
        isDragging = false
        return true
    }

    /// Idempotently releases an active drag at its last known point before discarding ownership state.
    @discardableResult
    func cleanup(reason: CleanupReason) -> CleanupResult {
        guard let state else {
            return .inactive
        }
        logInfo(.mouse, "Releasing active drag during lifecycle cleanup: \(reason.rawValue)")
        return endDrag(at: state.point, modifiers: state.modifiers) ? .released : .releaseFailed
    }

    // MARK: - Private

    private struct DragState {
        let origin: GlobalPoint
        var point: GlobalPoint
        let modifiers: CGEventFlags

        func event(phase: DragMouseEvent.Phase) -> DragMouseEvent {
            DragMouseEvent(phase: phase, point: point, modifiers: modifiers)
        }
    }

    private let eventPoster: any DragEventPosting
    private var state: DragState?
}
