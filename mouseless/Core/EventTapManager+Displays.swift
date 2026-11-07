import AppKit

// MARK: - EventTapManager + Displays

extension EventTapManager {
    func observeDisplayChanges() {
        guard displayObserver == nil else {
            return
        }
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displayConfigurationDidChange()
            }
        }
    }

    func stopObservingDisplayChanges() {
        if let displayObserver {
            NotificationCenter.default.removeObserver(displayObserver)
        }
        displayObserver = nil
    }

    /// Plug, unplug, resolution, arrangement or clamshell change. Overlays, the Grid layout and scanned target
    /// frames belong to the old arrangement, so an active Hint/Grid/Action/Scroll mode ends like Escape (a drag it
    /// started is released at its last point). Command-layer movement keeps going: every step reads the rebuilt
    /// `ScreenGeometry.current`.
    func displayConfigurationDidChange() {
        guard isRunning, isSpecialMode else {
            return
        }
        logInfo(.eventTap, "Display configuration changed: cancelling active mode")
        cancelActiveInteraction(reason: .displayReconfiguration)
    }
}
