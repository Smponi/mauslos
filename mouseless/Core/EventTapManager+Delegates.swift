import Cocoa
import CoreGraphics

// MARK: - EventTapManager + HintModeDelegate

/// Delegate conformance for EventTapManager
extension EventTapManager: HintModeDelegate {
    func hintModeDidMoveCursor(to point: CGPoint) {
        movePointer(to: point)
    }

    func hintModeDidSelectElement(at point: CGPoint) {
        if interactionSession.isDragging {
            movePointer(to: point)
            interactionSession.endDrag(at: point, modifiers: settings.dragModeModifierFlags)
            mouseController.invalidatePositionCache()
            exitHintMode()
            return
        }
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.hintMode[0x31] {
            scheduleDelayedEffect { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitHintMode()
            }
            return
        }

        // Legacy fallback
        scheduleDelayedEffect { [self] in
            mouseController.click(modifiers: [])
            exitHintMode()
        }
    }

    func hintModeDidCancel() {
        exitHintMode(reason: .cancellation)
    }
}

// MARK: - EventTapManager + GridModeDelegate

/// Grid Mode Delegate Conformance
extension EventTapManager: GridModeDelegate {
    func gridModeDidMoveCursor(to point: CGPoint) {
        movePointer(to: point)
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        if interactionSession.isDragging {
            movePointer(to: point)
            interactionSession.endDrag(at: point, modifiers: settings.dragModeModifierFlags)
            mouseController.invalidatePositionCache()
            exitGridMode()
            return
        }
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            scheduleDelayedEffect { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitGridMode()
            }
            return
        }

        // Legacy fallback
        scheduleDelayedEffect { [self] in
            switch action {
            case .leftClick:
                mouseController.click(modifiers: [])
            case .rightClick:
                mouseController.rightClick(modifiers: [])
            }
            exitGridMode()
        }
    }

    func gridModeDidClick(action: GridClickAction) {
        logDebug(.gridMode, "didClick: \(action)")

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            scheduleDelayedEffect { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitGridMode()
            }
            return
        }

        // Legacy fallback
        scheduleDelayedEffect { [self] in
            switch action {
            case .leftClick:
                logDebug(.mouse, "Click: left")
                mouseController.click(modifiers: [])
            case .rightClick:
                logDebug(.mouse, "Click: right")
                mouseController.rightClick(modifiers: [])
            }
            exitGridMode()
        }
    }

    func gridModeDidCancel() {
        exitGridMode(reason: .cancellation)
    }
}

// MARK: - EventTapManager + VIMModeDelegate

extension EventTapManager: VIMModeDelegate {
    func vimModeDidChangeState(_ newState: VIMState) {
        guard isRunning else {
            return
        }
        NotificationCenter.default.post(
            name: .vimModeStateChanged,
            object: nil,
            userInfo: ["state": newState]
        )
    }

    func vimModeDidRequestHintMode() {
        enterHintMode()
    }

    func vimModeDidRequestGridMode() {
        enterGridMode()
    }

    func vimModeDidRequestMovement(_: CGVector) {
        // Movement handled via return value in handleKeyEvent
    }

    func vimModeDidRequestAction(_ action: VIMAction) {
        handleVIMAction(action)
    }

    func vimModeDidUpdateLeaderSequence(_ keys: [UInt16]) {
        guard isRunning else {
            return
        }
        NotificationCenter.default.post(
            name: .vimLeaderSequenceUpdated,
            object: nil,
            userInfo: ["keys": keys]
        )
    }
}

extension EventTapManager {
    func scheduleDelayedEffect(_ effect: @escaping @MainActor () -> Void) {
        pendingEffectTask?.cancel()
        if let pendingEffectTask {
            drainingEffectTasks.append(pendingEffectTask)
        }
        pendingEffectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled, self?.isRunning == true else {
                return
            }
            effect()
            self?.pendingEffectTask = nil
        }
    }
}

// MARK: - EventTapManager + ActionModeDelegate

extension EventTapManager: ActionModeDelegate {
    func actionModeDidExecute(action _: ActionItem) {
        exitActionMode()
    }

    func actionModeDidCancel() {
        exitActionMode()
    }
}

// MARK: - EventTapManager + ScrollModeDelegate

extension EventTapManager: ScrollModeDelegate {
    func scrollModeDidActivate() {
        // Hints are showing — mode stays .scroll
    }

    func scrollModeDidSelectTarget() {
        // Target selected — scroll keys now active via tick()
    }

    func scrollModeDidCancel() {
        exitScrollMode()
    }
}
