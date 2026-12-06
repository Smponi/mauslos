import Foundation
import Synchronization

// MARK: - SecureFocusObservationCallback

/// Invalidates value state synchronously on the AX callback before handing lifecycle work to MainActor.
nonisolated final class SecureFocusObservationCallback: Sendable {
    // MARK: - Lifecycle

    init(
        monitor: SecureFocusMonitor,
        stateStore: SecureFocusStateStore,
        pid: pid_t,
        generation: UInt64
    ) {
        target = TargetBox(monitor: monitor)
        self.stateStore = stateStore
        self.pid = pid
        self.generation = generation
    }

    // MARK: - Internal

    func receive() {
        stateStore.invalidate(generation: generation, pid: pid)
        Task { @MainActor [target, pid, generation] in
            target.monitor()?.observerDidChange(pid: pid, generation: generation)
        }
    }

    // MARK: - Private

    private final class TargetBox: Sendable {
        // MARK: - Lifecycle

        init(monitor: SecureFocusMonitor) {
            state = Mutex(Target(monitor: monitor))
        }

        // MARK: - Internal

        func monitor() -> SecureFocusMonitor? {
            state.withLock(\.monitor)
        }

        // MARK: - Private

        private struct Target: Sendable {
            weak var monitor: SecureFocusMonitor?
        }

        private let state: Mutex<Target>
    }

    private let target: TargetBox
    private let stateStore: SecureFocusStateStore
    private let pid: pid_t
    private let generation: UInt64
}
