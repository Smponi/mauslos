import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Effects

/// Applies the router's effects on the MainActor, in decision order, and keeps the router's mode in step with
/// mode changes that start on main (ADR 0011).
extension EventTapManager {
    // MARK: - Internal

    /// Drains the effect queue. Re-entrant calls (an effect whose handling routes nothing but triggers a drain)
    /// are absorbed by the outer loop.
    func drainInputEffects() {
        guard !isDrainingEffects else {
            return
        }
        isDrainingEffects = true
        defer { isDrainingEffects = false }
        while true {
            let enqueuedAt = router.effects.take(into: &effectBatch)
            guard !effectBatch.isEmpty else {
                break
            }
            let latency = InputPipelineInstrumentation.effectsApplied(count: effectBatch.count, enqueuedAt: enqueuedAt)
            if let latency {
                onEffectsApplied?(latency)
            }
            for stamped in effectBatch {
                apply(stamped)
            }
        }
        effectBatch.removeAll(keepingCapacity: true)
    }

    /// Mouse input seen by the tap: the router may cancel the activation tap and revoke preparation (coalesced).
    func noteMouseInput(_ input: MouseInput) {
        router.noteMouse(input)
    }

    /// Runs `body` as one mode change: nested mode functions (entering Hint passes through `.inactive`) do not
    /// leak intermediate modes to the router; the outermost transaction reports only the final one.
    func withModeTransaction(_ body: () -> Void) {
        modeTransactionDepth += 1
        body()
        modeTransactionDepth -= 1
        if modeTransactionDepth == 0 {
            reconcileRouterMode()
        }
    }

    /// Main ended or changed a mode on its own: the router adopts it unless it already decided something newer
    /// (whose effects are still queued and will bring main back in line).
    func reconcileRouterMode() {
        guard isRunning, mode != routerMode else {
            return
        }
        guard let generation = router.adopt(mode, basedOn: appliedGeneration) else {
            InputPipelineInstrumentation.modeAdoptionRejected()
            return
        }
        appliedGeneration = generation
        routerMode = mode
    }

    func refreshRoutingSnapshot() {
        router.update(RoutingSnapshot(settings: settings))
    }

    /// Every settings write lands in `settingsStore`; one refresh per main turn copies the new values.
    func observeSettingsChanges() {
        guard settingsObserver == nil else {
            return
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: settingsStore,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleSnapshotRefresh()
            }
        }
    }

    func stopObservingSettingsChanges() {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
        settingsObserver = nil
        isSnapshotRefreshScheduled = false
    }

    // MARK: - Private

    private func scheduleSnapshotRefresh() {
        guard !isSnapshotRefreshScheduled else {
            return
        }
        isSnapshotRefreshScheduled = true
        // After the write: `@Published` mirrors and their stored blobs are both updated by then.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.performScheduledSnapshotRefresh()
            }
        }
    }

    private func performScheduledSnapshotRefresh() {
        guard isSnapshotRefreshScheduled else {
            return
        }
        isSnapshotRefreshScheduled = false
        let wasHintModeEnabled = router.read(\.snapshot.hintModeEnabled)
        refreshRoutingSnapshot()
        // While Hint Mode is off no quiet timer runs, so the input/content bursts stay open and swallow events.
        // Turning it on must start a fresh preparation itself rather than wait for an event outside those bursts.
        if !wasHintModeEnabled, settings.hintModeEnabled {
            hintController.invalidatePreparation()
        }
    }

    private func apply(_ stamped: StampedEffect) {
        guard isRunning else {
            return
        }
        withModeTransaction {
            switch stamped.effect {
            case let .entered(entry):
                followRouter(to: entry.mode, generation: stamped.generation)
                enter(entry)
            case let .exited(previous, reason):
                followRouter(to: .inactive, generation: stamped.generation)
                leave(previous, reason: reason)
            case .enteredCommandLayer:
                followRouter(to: .command, generation: stamped.generation)
                if isSpecialMode {
                    cancelActiveInteraction(reason: .incompatibleModeChange)
                }
                mode = .command
            case let .tapReenabled(reason):
                tapWasReenabled(reason, generation: stamped.generation)
            default:
                applyKeyEffect(stamped)
            }
        }
    }

    /// Effects that do not change the mode. Mode-bound ones apply only in the generation they were decided in.
    private func applyKeyEffect(_ stamped: StampedEffect) {
        let isCurrent = stamped.generation == appliedGeneration
        switch stamped.effect {
        case let .commandAction(action, keyCode):
            guard isCurrent, mode == .command else {
                return InputPipelineInstrumentation.staleEffectDropped()
            }
            applyCommandAction(action, keyCode: keyCode)
        case let .modeKey(keyMode, input):
            guard isCurrent, mode == keyMode else {
                return InputPipelineInstrumentation.staleEffectDropped()
            }
            handleModeKey(keyMode, input)
        case let .motionKeyReleased(keyCode):
            stopContinuousAction(for: keyCode)
        case let .precisionChanged(held):
            isPrecisionHeld = held
        case .invalidatePreparation:
            hintController.invalidatePreparation()
        case .clickEcho:
            applyClickEcho()
        case .clickEchoEnded:
            endClickEcho()
        case .entered,
             .exited,
             .enteredCommandLayer,
             .tapReenabled:
            break
        }
    }

    private func followRouter(to target: InputMode, generation: UInt64) {
        appliedGeneration = generation
        routerMode = target
    }

    private func enter(_ entry: ModeEntry) {
        switch entry {
        case let .hint(drag):
            enterHintMode(inDragMode: drag)
        case .activationTap:
            logDebug(.eventTap, "Activation tap: show hints")
            enterHintMode(inDragMode: false)
        case let .grid(drag):
            enterGridMode(inDragMode: drag)
        case .action:
            enterActionMode()
        case .scroll:
            enterScrollMode()
        }
    }

    /// The router is inactive now. Main leaves whatever it shows — normally `previous`; if main had already
    /// left it (or entered something the router never adopted), the router's state still wins.
    private func leave(_ previous: InputMode, reason: ModeExit) {
        switch mode {
        case .inactive:
            break
        case .command:
            leaveCommandLayer()
        case .hint:
            if previous == .hint, reason == .cancellation {
                logDebug(.eventTap, "Hint mode left by the router")
            }
            exitHintMode(reason: .cancellation)
        case .grid:
            exitGridMode(reason: .cancellation)
        case .action:
            exitActionMode()
        case .scroll:
            exitScrollMode()
        }
    }

    private func tapWasReenabled(_ reason: TapDisableReason, generation: UInt64) {
        switch reason {
        case .timeout:
            logWarn(.eventTap, "Event tap disabled by timeout; re-enabled, active interaction cancelled")
            followRouter(to: .inactive, generation: generation)
            cancelActiveInteraction(reason: .eventTapFailure)
        case .userInput:
            logInfo(.eventTap, "Event tap disabled by user input; re-enabled")
        }
    }
}

// MARK: - RoutingSnapshot + Settings

extension RoutingSnapshot {
    /// Copies everything the router reads. MainActor: `SettingsProviding` is main state.
    init(settings: SettingsProviding) {
        self.init(
            activation: settings.activationModifiers,
            matchPolicy: settings.activationMatchPolicy,
            tapThreshold: settings.activationTapThreshold,
            tapToShowHints: settings.tapToShowHints,
            hintModeEnabled: settings.hintModeEnabled,
            gridModeEnabled: settings.gridModeEnabled,
            actionModeEnabled: settings.actionModeEnabled,
            scrollModeEnabled: settings.scrollModeEnabled,
            keyMapping: settings.keyMapping,
            clickConfigKeys: KeyCodeSet(settings.modeClickConfig.normalMode.keys)
        )
    }
}
