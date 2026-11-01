import Cocoa
import CoreGraphics

// MARK: - EventTapManager + HintModeDelegate

/// Delegate conformance for EventTapManager
extension EventTapManager: HintModeDelegate {
    func hintModeDidMoveCursor(to point: GlobalPoint) {
        movePointer(to: point)
    }

    func hintModeDidSelectElement(at point: GlobalPoint) {
        if interactionSession.isDragging {
            movePointer(to: point)
            interactionSession.endDrag(at: point, modifiers: settings.dragModeModifierFlags)
            exitHintMode()
            return
        }
        NotificationCenter.default.post(name: .hintTargetSelected, object: nil)
        let clickConfig = settings.modeClickConfig.hintMode[0x31]
        exitHintMode()
        performClick(clickConfig.map { MouseClick($0) } ?? .left, at: point)
    }

    func hintModeDidCancel() {
        exitHintMode(reason: .cancellation)
    }
}

// MARK: - EventTapManager + GridModeDelegate

/// Grid Mode Delegate Conformance
extension EventTapManager: GridModeDelegate {
    func gridModeDidMoveCursor(to point: GlobalPoint) {
        movePointer(to: point)
    }

    func gridModeDidSelectPosition(_ point: GlobalPoint, action: GridClickAction) {
        if interactionSession.isDragging {
            movePointer(to: point)
            interactionSession.endDrag(at: point, modifiers: settings.dragModeModifierFlags)
            exitGridMode()
            return
        }
        let click = gridClick(for: action)
        exitGridMode()
        performClick(click, at: point)
    }

    func gridModeDidClick(action: GridClickAction) {
        logDebug(.gridMode, "didClick: \(action)")
        let click = gridClick(for: action)
        exitGridMode()
        mouseController.click(click, at: nil)
    }

    func gridModeDidCancel() {
        exitGridMode(reason: .cancellation)
    }

    /// The Space click config (0x31) wins over the legacy right-click modifier when set (known quirk, see
    /// known-issues.md).
    private func gridClick(for action: GridClickAction) -> MouseClick {
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            return MouseClick(clickConfig)
        }
        return action == .rightClick ? .right : .left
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
    /// Runs `effect` after `delay` unless the runtime stops first; drained by `drain()`.
    func scheduleDelayedEffect(after delay: Duration, _ effect: @escaping @MainActor () -> Void) {
        pendingEffectTask?.cancel()
        if let pendingEffectTask {
            drainingEffectTasks.append(pendingEffectTask)
        }
        pendingEffectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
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
