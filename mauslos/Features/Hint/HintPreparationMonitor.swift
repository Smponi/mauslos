import AppKit

// MARK: - HintPreparationMonitoring

@MainActor
protocol HintPreparationMonitoring {
    func start(onChange: @escaping @MainActor () -> Void)
    func stop()
}

// MARK: - SystemHintPreparationMonitor

/// Observes app activation, wake/sleep, Space and screen changes; never records names, text or coordinates. Keyboard
/// and mouse input reach preparation through the event tap instead (coalesced per burst, `PreparationActivity`), so
/// no per-key `NSEvent` monitor wakes main.
@MainActor
final class SystemHintPreparationMonitor: HintPreparationMonitoring {
    // MARK: - Internal

    func start(onChange: @escaping @MainActor () -> Void) {
        stop()
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { _ in MainActor.assumeIsolated { onChange() } })
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { onChange() } }
    }

    func stop() {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
    }

    // MARK: - Private

    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
}
