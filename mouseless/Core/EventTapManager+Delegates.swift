import Cocoa
import CoreGraphics

// MARK: - EventTapManager + HintModeDelegate

/// Delegate conformance for EventTapManager
extension EventTapManager: HintModeDelegate {
    func hintModeDidMoveCursor(to point: CGPoint) {
        mouseController.moveTo(point)
    }

    func hintModeDidSelectElement(at point: CGPoint) {
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.hintMode[0x31] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.mouseController.click(modifiers: [])
            self.exitHintMode()
        }
    }

    func hintModeDidCancel() {
        exitHintMode()
    }

    // MARK: - Hint Mode Drag Operations

    func hintModeDidStartDrag() {
        logInfo(.hintMode, "Starting drag")
        mouseController.toggleDrag(modifiers: [])
    }

    func hintModeDidCompleteDrag(at point: CGPoint) {
        logInfo(.hintMode, "Completing drag at \(point)")
        mouseController.moveTo(point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            mouseController.toggleDrag(modifiers: []) // Release drag
            exitHintMode()
        }
    }

    func hintModeDidCancelDrag() {
        logInfo(.hintMode, "Cancelling drag")
        mouseController.toggleDrag(modifiers: []) // Release drag
    }
}

// MARK: - EventTapManager + GridModeDelegate

/// Grid Mode Delegate Conformance
extension EventTapManager: GridModeDelegate {
    func gridModeDidMoveCursor(to point: CGPoint) {
        mouseController.moveTo(point)
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
        exitGridMode()
    }

    // MARK: - Grid Mode Drag Operations

    func gridModeDidStartDrag() {
        logInfo(.gridMode, "Starting drag")
        mouseController.toggleDrag(modifiers: [])
    }

    func gridModeDidCompleteDrag(at point: CGPoint) {
        logInfo(.gridMode, "Completing drag at \(point)")
        mouseController.moveTo(point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            mouseController.toggleDrag(modifiers: []) // Release drag
            exitGridMode()
        }
    }

    func gridModeDidCancelDrag() {
        logInfo(.gridMode, "Cancelling drag")
        mouseController.toggleDrag(modifiers: []) // Release drag
    }
}

// MARK: - EventTapManager + VIMModeDelegate

extension EventTapManager: VIMModeDelegate {
    func vimModeDidChangeState(_ newState: VIMState) {
        // Notify UI about state change (for indicator update)
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .vimModeStateChanged,
                object: nil,
                userInfo: ["state": newState]
            )
        }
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
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .vimLeaderSequenceUpdated,
                object: nil,
                userInfo: ["keys": keys]
            )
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
