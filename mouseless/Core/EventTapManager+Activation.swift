import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Activation

/// Command layer (hold), tap gesture (tap → hints) and key-down/key-up pairing. ADR 0008.
extension EventTapManager {
    /// Opens the layer on the entry rule, keeps it on the in-layer rule. Runs only for `.inactive`/`.command`.
    func updateCommandLayer(flags: CGEventFlags) {
        switch mode {
        case .inactive:
            if settings.activationModifiers.allowsEntry(flags, policy: settings.activationMatchPolicy) {
                mode = .command
            }
        case .command:
            if !settings.activationModifiers.allowsStaying(flags, policy: settings.activationMatchPolicy) {
                leaveCommandLayer()
            }
        case .hint,
             .grid,
             .action,
             .scroll:
            break
        }
    }

    /// Ends the layer and any motion it started. Keys still down stay in `consumedKeyDowns`, so their key-ups and
    /// auto-repeats never reach the app.
    func leaveCommandLayer() {
        mode = .inactive
        guard !movementVectors.isEmpty || !scrollVectors.isEmpty else {
            return
        }
        movementVectors.removeAll()
        scrollVectors.removeAll()
        stopTimer()
        mouseController.stopScrolling()
    }

    func routeCommandMode(type: CGEventType, keyCode: UInt16) -> EventRoutingDecision {
        guard mode == .command else {
            return .continueRouting
        }
        guard type == .keyDown || type == .keyUp else {
            return .passThrough
        }
        // Key-ups of consumed key-downs were handled by `routeConsumedKeyCompletion`; any other key-up belongs to
        // a press the app saw and must reach it.
        guard type == .keyDown, let action = settings.action(for: keyCode) else {
            return .continueRouting
        }
        consumedKeyDowns.insert(keyCode)
        handleKeyDown(action: action, keyCode: keyCode)
        return .consume
    }

    /// Completes presses the command layer consumed: their key-up is always consumed (and stops that key's motion);
    /// auto-repeats are consumed once the layer is gone. A fresh key-down means its key-up was lost (tap disabled):
    /// forget it and route normally.
    func routeConsumedKeyCompletion(type: CGEventType, event: CGEvent, keyCode: UInt16) -> EventRoutingDecision {
        guard type == .keyDown || type == .keyUp, consumedKeyDowns.contains(keyCode) else {
            return .continueRouting
        }
        if type == .keyUp {
            consumedKeyDowns.remove(keyCode)
            stopContinuousAction(for: keyCode)
            return .consume
        }
        guard event.getIntegerValueField(.keyboardEventAutorepeat) != 0 else {
            consumedKeyDowns.remove(keyCode)
            return .continueRouting
        }
        return mode == .command ? .continueRouting : .consume
    }

    /// Feeds the tap detector. A completed tap shows hints (or hides them again); everything else continues routing.
    func routeActivationGesture(type: CGEventType, flags: CGEventFlags) -> EventRoutingDecision {
        switch type {
        case .flagsChanged:
            let range = ActivationGestureDetector.tapThresholdRange
            activationGesture.tapThreshold = min(
                max(settings.activationTapThreshold, range.lowerBound),
                range.upperBound
            )
            let input = ActivationGestureDetector.classify(flags, activation: settings.activationModifiers)
            guard activationGesture.handle(input, at: clock()) else {
                return .continueRouting
            }
            return completeActivationTap()
        case .keyDown:
            activationGesture.reset()
            return .continueRouting
        default:
            return .continueRouting
        }
    }

    // MARK: - Private

    private func completeActivationTap() -> EventRoutingDecision {
        guard settings.tapToShowHints, settings.hintModeEnabled, !isSecureInputEnabled() else {
            return .continueRouting
        }
        switch mode {
        case .inactive,
             .command:
            logDebug(.eventTap, "Activation tap: show hints")
            enterHintMode(inDragMode: false)
            // The release reaches apps like any modifier release; they saw the press.
            return .passThrough
        case .hint:
            logDebug(.eventTap, "Activation tap: hide hints")
            exitHintMode(reason: .cancellation)
            // Hint mode swallowed the press, so swallow the release too.
            return .consume
        case .grid,
             .action,
             .scroll:
            return .continueRouting
        }
    }

    private func stopContinuousAction(for keyCode: UInt16) {
        let stoppedMovement = movementVectors.removeValue(forKey: keyCode) != nil
        let stoppedScroll = scrollVectors.removeValue(forKey: keyCode) != nil
        guard stoppedMovement || stoppedScroll, movementVectors.isEmpty, scrollVectors.isEmpty else {
            return
        }
        stopTimer()
        mouseController.stopScrolling()
    }
}
