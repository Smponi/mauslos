import CoreGraphics

// MARK: - EventTapManager + Motion

/// Continuous pointer movement and scrolling on the display clock (ADR 0009). Keys only edit `movementVectors` /
/// `scrollVectors`; each frame turns elapsed time into displacement through the motion models.
extension EventTapManager {
    // MARK: - Clock

    /// Starts the frame clock on the display under the pointer if a motion key went down while idle. A new hold
    /// reads a fresh settings snapshot (hot path never touches `UserSettings`) and the real cursor position.
    func startMotionIfNeeded() {
        guard !frameDriver.isRunning else {
            return
        }
        pointerMotion = PointerMotionModel(profile: PointerMotionProfile(
            cruiseSpeed: settings.pointerSpeed,
            accelerates: settings.pointerAcceleration
        ))
        scrollMotion = ScrollMotionModel(profile: ScrollMotionProfile(settings: settings))
        lastFrameTimestamp = nil
        mouseController.invalidatePositionCache()
        frameDriver.onFrame = { [weak self] tick in
            self?.motionFrame(tick)
        }
        frameDriver.start(on: displayGeometry().display(containing: mouseController.currentPosition)?.id)
    }

    /// Idle again: no link, no wakeups.
    func stopMotion() {
        frameDriver.stop()
        lastFrameTimestamp = nil
        pointerMotion.reset()
        scrollMotion.reset()
    }

    func motionFrame(_ tick: FrameTick) {
        // First frame of a hold: one frame interval, so the pointer reacts on the next vsync.
        let interval = tick.targetTimestamp - (lastFrameTimestamp ?? tick.timestamp)
        lastFrameTimestamp = tick.targetTimestamp

        let direction = sum(movementVectors)
        if direction == .zero {
            pointerMotion.reset()
        } else {
            stepPointer(by: pointerMotion.step(direction: direction, precise: isPrecisionHeld, interval: interval))
        }

        let scrollDirection = sum(scrollVectors)
        if scrollDirection == .zero {
            scrollMotion.reset()
        } else {
            let delta = scrollMotion.step(direction: scrollDirection, interval: interval)
            let target = mode == .scroll ? scrollController.scrollTargetPoint : nil
            mouseController.scroll(dx: delta.dx, dy: delta.dy, at: target)
        }

        // Follow the pointer onto another display so frames match that display's refresh rate.
        if let display = displayGeometry().display(containing: mouseController.currentPosition),
           display.id != frameDriver.displayID {
            frameDriver.start(on: display.id)
        }
    }

    /// ⇧ while moving = precision speed. Tracked from every key/flags event the tap sees; ADR 0008 keeps the layer
    /// open when ⇧ is added after entry.
    func updatePrecisionModifier(type: CGEventType, flags: CGEventFlags) {
        guard type == .flagsChanged || type == .keyDown else {
            return
        }
        isPrecisionHeld = flags.contains(.maskShift)
    }

    // MARK: - Pointer

    func movePointer(to point: GlobalPoint) {
        if interactionSession.isDragging {
            let target = displayGeometry().clamp(point)
            interactionSession.updateDrag(to: target)
            mouseController.adoptPosition(target)
        } else {
            mouseController.moveTo(point)
        }
    }

    func handleDragCommand(modifiers: CGEventFlags) {
        let point = mouseController.currentPosition
        if interactionSession.isDragging {
            interactionSession.endDrag(at: point, modifiers: modifiers)
            mouseController.adoptPosition(point)
        } else {
            interactionSession.beginDrag(at: point, modifiers: modifiers)
        }
    }

    /// Moves the pointer to `target` (a hover the target app can react to), then clicks there after the policy's
    /// hover lead. The down/up pairs post together, so cancelling the delayed click never leaves a button down.
    func performClick(_ click: MouseClick, at target: GlobalPoint) {
        mouseController.moveTo(target)
        let location = displayGeometry().clamp(target)
        guard clickPolicy.hoverLead > .zero else {
            mouseController.click(click, at: location)
            return
        }
        scheduleDelayedEffect(after: clickPolicy.hoverLead) { [self] in
            mouseController.click(click, at: location)
        }
    }

    // MARK: - Scroll

    /// One discrete scroll step (VIM): what one frame of the old 62.5-Hz timer posted.
    func scrollOneStep(_ direction: CGVector) {
        let pixels = settings.scrollSpeed * 2
        mouseController.scroll(
            dx: Int32((direction.dx * pixels).rounded()),
            dy: Int32((direction.dy * pixels).rounded()),
            at: nil
        )
    }

    // MARK: - Private

    private func stepPointer(by delta: CGVector) {
        guard interactionSession.isDragging else {
            mouseController.move(by: delta)
            return
        }
        let target = displayGeometry().step(from: mouseController.currentPosition, by: delta)
        interactionSession.updateDrag(to: target)
        mouseController.adoptPosition(target)
    }

    private func sum(_ vectors: [UInt16: CGVector]) -> CGVector {
        vectors.values.reduce(CGVector.zero) { CGVector(dx: $0.dx + $1.dx, dy: $0.dy + $1.dy) }
    }
}

extension ScrollMotionProfile {
    /// `scrollSpeed` keeps its meaning: × 2 px per 62.5-Hz tick, now as px/s.
    init(settings: SettingsProviding) {
        self.init(
            speed: settings.scrollSpeed * 2 * Self.legacyTicksPerSecond,
            accelerates: settings.scrollAcceleration,
            maxFactor: settings.scrollAccelerationMax
        )
    }
}
