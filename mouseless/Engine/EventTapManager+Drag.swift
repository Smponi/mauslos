import CoreGraphics

// MARK: - DragPick

/// Hint/Grid (Drag) in progress: first selection is the source, second the drop target. Nothing is pressed while
/// picking, so cancelling at any point leaves the screen untouched.
struct DragPick: Equatable {
    let picker: DragPicker
    var source: GlobalPoint?
}

// MARK: - EventTapManager + Drag

/// Keyboard drag and drop (docs/architecture/interaction-lifecycle.md):
/// - **Pick drag** (Hint/Grid Drag): pick source → pick target → `DragGesturePlayer` plays a hardware-like gesture on
///   its own display clock. Button down only while the gesture plays (well under a second).
/// - **Live drag** (Toggle Drag): press at the pointer, carry with motion keys, toggle again to drop.
/// Every press/release still goes through `InteractionSession` (Invariant 5).
extension EventTapManager {
    // MARK: - Pick

    func beginDragPick(_ picker: DragPicker) {
        dragPick = DragPick(picker: picker, source: nil)
        dragFeedback?.present(.pickSource(picker))
    }

    /// A Hint/Grid selection while a drag pick runs. False: no pick — the caller clicks as usual.
    func handleDragPickSelection(at point: GlobalPoint) -> Bool {
        guard var pick = dragPick else {
            return false
        }
        guard let source = pick.source else {
            pick.source = point
            dragPick = pick
            // Hover the source: the pointer itself shows what was picked, and hover-revealed drag handles appear.
            mouseController.moveTo(point)
            dragFeedback?.present(.pickTarget(pick.picker, source: point))
            reactivatePicker(pick.picker)
            logInfo(.mouse, "Drag source picked")
            return true
        }
        // Gesture first, then the mode exit: the source marker stays up without a flicker.
        dragPick = nil
        performDragGesture(from: source, to: point)
        switch pick.picker {
        case .hint:
            exitHintMode()
        case .grid:
            exitGridMode()
        }
        return true
    }

    /// ⌫ with nothing typed while picking the target: back to choosing the source.
    @discardableResult
    func repickDragSource() -> Bool {
        guard var pick = dragPick, pick.source != nil else {
            return false
        }
        pick.source = nil
        dragPick = pick
        dragFeedback?.present(.pickSource(pick.picker))
        reactivatePicker(pick.picker)
        return true
    }

    /// A Hint/Grid mode ended (selection or Escape): forget the pick. A gesture it started keeps its feedback.
    func endDragPick() {
        guard dragPick != nil else {
            return
        }
        dragPick = nil
        if dragGesture == nil {
            dragFeedback?.dismiss()
        }
    }

    /// Terminal paths (cancel, mode change, disable, sleep, display change): stop everything drag-related. A gesture
    /// with the button down returns to its source first, so the caller's `InteractionSession.cleanup` drops the item
    /// where it came from — an aborted drag moves nothing.
    func resetDragInteraction() {
        // Only drag guidance goes away: other HUD notices (zero hints, activation change) are not ours to dismiss.
        let showsDragFeedback = dragPick != nil || dragGesture != nil || interactionSession.isDragging
        cancelDragGesture()
        dragPick = nil
        if showsDragFeedback {
            dragFeedback?.dismiss()
        }
    }

    // MARK: - Gesture

    func performDragGesture(from source: GlobalPoint, to target: GlobalPoint) {
        cancelDragGesture()
        let geometry = displayGeometry()
        let player = DragGesturePlayer(
            source: geometry.clamp(source),
            target: geometry.clamp(target),
            policy: dragGesturePolicy
        )
        dragGesture = player
        movementVectors.removeAll()
        stopMotion()
        mouseController.moveTo(player.source)
        dragFeedback?.present(.dropping(source: player.source))
        gestureFrameDriver.onFrame = { [weak self] tick in
            self?.dragGestureFrame(tick)
        }
        gestureFrameDriver.start(on: geometry.display(containing: player.source)?.id)
    }

    func dragGestureFrame(_ tick: FrameTick) {
        guard var player = dragGesture else {
            gestureFrameDriver.stop()
            return
        }
        let outputs = player.advance(to: tick.targetTimestamp)
        dragGesture = player
        for output in outputs where !apply(output) {
            logWarn(.mouse, "Drag gesture could not press; aborted")
            finishDragGesture()
            return
        }
        if player.isFinished {
            finishDragGesture()
        }
    }

    // MARK: - Live drag

    func handleDragCommand(modifiers: CGEventFlags) {
        guard dragGesture == nil else {
            return
        }
        let point = mouseController.currentPosition
        if interactionSession.isDragging {
            interactionSession.endDrag(at: point, modifiers: modifiers)
            mouseController.adoptPosition(point)
            dragFeedback?.dismiss()
        } else if interactionSession.beginDrag(at: point, modifiers: modifiers) {
            dragFeedback?.present(.holding(origin: point))
        }
    }

    // MARK: - Private

    private func reactivatePicker(_ picker: DragPicker) {
        switch picker {
        case .hint:
            hintController.deactivate()
            hintController.activate()
        case .grid:
            gridController.deactivate()
            gridController.activate()
        }
    }

    /// Posts one gesture output. False only when the press failed (nothing to release).
    private func apply(_ output: DragGestureOutput) -> Bool {
        let modifiers = settings.dragModeModifierFlags
        switch output {
        case let .press(point):
            return interactionSession.beginDrag(at: point, modifiers: modifiers)
        case let .drag(point):
            interactionSession.updateDrag(to: point)
            mouseController.adoptPosition(point)
        case let .release(point):
            // A failed up keeps the session; the next lifecycle cleanup retries it.
            interactionSession.endDrag(at: point, modifiers: modifiers)
            mouseController.adoptPosition(point)
        }
        return true
    }

    private func finishDragGesture() {
        gestureFrameDriver.stop()
        gestureFrameDriver.onFrame = nil
        dragGesture = nil
        dragFeedback?.dismiss()
    }

    private func cancelDragGesture() {
        guard let player = dragGesture else {
            return
        }
        if player.isPressed, interactionSession.isDragging {
            interactionSession.updateDrag(to: player.source)
            mouseController.adoptPosition(player.source)
        }
        finishDragGesture()
        logInfo(.mouse, "Drag gesture cancelled")
    }
}
