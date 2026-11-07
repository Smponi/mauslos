import CoreGraphics

// MARK: - EventTapManager + Hosting

/// Where the tap pair runs (ADR 0011): its own thread by default, the main run loop while VIM is opted in.
extension EventTapManager {
    /// VIM's state machine is MainActor and decides inside the pipeline, so it keeps the main-run-loop tap
    /// (experimental, default off — Invariant 10). Everyone else gets the thread.
    var preferredHosting: EventTapHosting {
        settings.vimModeEnabled ? .mainRunLoop : .dedicatedThread
    }

    func installTapHost(hosting: EventTapHosting) -> Bool {
        let host = EventTapHost(context: EventTapContext(
            router: router, relay: mainRelay, factory: tapFactory, hosting: hosting
        ))
        guard host.start() else {
            retiredTapHosts.append(host)
            return false
        }
        tapHost = host
        return true
    }

    func removeTapHost() {
        guard let tapHost else {
            return
        }
        tapHost.stop()
        retiredTapHosts.append(tapHost)
        self.tapHost = nil
    }

    /// VIM toggled while running: move the taps. Router state (mode, pairs) survives; a failed reinstall is a
    /// tap failure like any other.
    func rehostTapIfNeeded() {
        guard isRunning, let tapHost, tapHost.hosting != preferredHosting else {
            return
        }
        removeTapHost()
        guard installTapHost(hosting: preferredHosting) else {
            logError(.eventTap, "Event tap could not be reinstalled after a VIM setting change")
            eventTapDidInvalidate()
            return
        }
        logInfo(.eventTap, "Event tap moved for VIM setting change")
    }
}
