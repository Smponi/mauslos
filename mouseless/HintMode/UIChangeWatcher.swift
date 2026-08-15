import Cocoa

/// MainActor debounce/lifecycle facade. AXObserver IPC and live handles stay on
/// the shared accessibility executor behind AccessibilityChangeObserving.
@MainActor
final class UIChangeWatcher {
    // MARK: - Lifecycle

    init(observer: (any AccessibilityChangeObserving)? = nil) {
        self.observer = observer ?? AccessibilityRuntime.shared.observer
    }

    // MARK: - Internal

    typealias ChangeCallback = @MainActor () -> Void

    func watch(pid: pid_t, onChange: @escaping ChangeCallback) {
        stopWatching()
        isWatching = true
        generation &+= 1
        let expectedGeneration = generation
        let observationToken = token
        currentPID = pid
        self.onChange = onChange

        retainForDrain(observationTask)
        observationTask = Task { [weak self, observer] in
            _ = await observer.watch(
                token: observationToken,
                pid: pid,
                generation: expectedGeneration,
                kind: .structural
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self,
                          generation == expectedGeneration,
                          currentPID == pid
                    else {
                        return
                    }
                    handleUIChange()
                }
            }
        }
        logDebug(.hintMode, "UIChangeWatcher started")
    }

    func stopWatching() {
        guard isWatching else {
            return
        }
        isWatching = false
        generation &+= 1
        let stopGeneration = generation
        let observationToken = token
        currentPID = nil
        onChange = nil
        debounceTask?.cancel()
        retainForDrain(debounceTask)
        debounceTask = nil
        retainForDrain(observationTask)
        observationTask?.cancel()
        observationTask = Task { [observer] in
            await observer.stop(token: observationToken, generation: stopGeneration)
        }
    }

    func drain() async {
        retainForDrain(observationTask)
        observationTask = nil
        while !drainingTasks.isEmpty {
            let pending = drainingTasks
            drainingTasks = []
            for task in pending {
                await task.value
            }
        }
    }

    // MARK: - Private

    private let observer: any AccessibilityChangeObserving
    private let token = UUID()
    private var currentPID: pid_t?
    private var onChange: ChangeCallback?
    private var debounceTask: Task<Void, Never>?
    private var observationTask: Task<Void, Never>?
    private var drainingTasks: [Task<Void, Never>] = []
    private var generation: UInt64 = 0
    private var isWatching = false

    private func retainForDrain(_ task: Task<Void, Never>?) {
        if let task {
            drainingTasks.append(task)
        }
    }

    private func handleUIChange() {
        debounceTask?.cancel()
        retainForDrain(debounceTask)
        debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(500))
                guard let self else {
                    return
                }
                onChange?()
                logDebug(.hintMode, "UI change invalidated hint cache")
            } catch {
                // A newer notification or lifecycle transition owns the callback.
            }
        }
    }
}
