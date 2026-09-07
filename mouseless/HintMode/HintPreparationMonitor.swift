import AppKit

// MARK: - HintPreparationMonitoring

@MainActor
protocol HintPreparationMonitoring {
    func start(onChange: @escaping @MainActor () -> Void)
    func stop()
}

// MARK: - SystemHintPreparationMonitor

/// Observes delivered input only; never consumes events or records keys, text or coordinates.
@MainActor
final class SystemHintPreparationMonitor: HintPreparationMonitoring {
    // MARK: - Internal

    func start(onChange: @escaping @MainActor () -> Void) {
        stop()
        let mask: NSEvent.EventTypeMask = [.keyDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in onChange() }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            onChange()
            return event
        }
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
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
        globalMonitor = nil
        localMonitor = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
    }

    // MARK: - Private

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
}
