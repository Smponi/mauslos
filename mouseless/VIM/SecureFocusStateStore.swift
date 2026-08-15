import Foundation
import Synchronization

// MARK: - SecureFocusStateStore

/// Lock-backed value cache shared by the AX callback and event-tap read path.
/// It never owns or invokes Accessibility objects.
nonisolated final class SecureFocusStateStore: Sendable {
    // MARK: - Internal

    struct Snapshot {
        let pid: pid_t?
        let generation: UInt64
        let knowledge: SecureFocusKnowledge
        let mustBlock: Bool
    }

    func begin(generation: UInt64, pid: pid_t?) {
        state.withLock { state in
            state = State(generation: generation, pid: pid)
        }
    }

    func markObserverActive(generation: UInt64, pid: pid_t) {
        state.withLock { state in
            guard state.generation == generation, state.pid == pid else {
                return
            }
            state.observerActive = true
        }
    }

    func invalidate(generation: UInt64, pid: pid_t) {
        state.withLock { state in
            guard state.generation == generation, state.pid == pid else {
                return
            }
            state.knowledge = .unknown
            state.validUntil = nil
        }
    }

    func commit(
        role: String,
        validUntil: ContinuousClock.Instant,
        generation: UInt64,
        pid: pid_t
    ) {
        state.withLock { state in
            guard state.generation == generation, state.pid == pid, state.observerActive else {
                return
            }
            state.knowledge = role == "AXSecureTextField" ? .secure : .nonSecure
            state.validUntil = validUntil
        }
    }

    func mustBlock(now: ContinuousClock.Instant) -> Bool {
        state.withLock { state in
            guard state.observerActive,
                  state.knowledge == .nonSecure,
                  let validUntil = state.validUntil,
                  now < validUntil
            else {
                return true
            }
            return false
        }
    }

    func validityRemaining(now: ContinuousClock.Instant) -> Duration? {
        state.withLock { state in
            state.validUntil.map { now.duration(to: $0) }
        }
    }

    func needsRecovery(now: ContinuousClock.Instant) -> Bool {
        state.withLock { state in
            guard state.observerActive, state.knowledge != .secure else {
                return false
            }
            guard state.knowledge == .nonSecure, let validUntil = state.validUntil else {
                return true
            }
            return now >= validUntil
        }
    }

    func snapshot(now: ContinuousClock.Instant) -> Snapshot {
        state.withLock { state in
            let mustBlock = !state.observerActive || state.knowledge != .nonSecure ||
                state.validUntil.map { now >= $0 } != false
            return Snapshot(
                pid: state.pid,
                generation: state.generation,
                knowledge: state.knowledge,
                mustBlock: mustBlock
            )
        }
    }

    // MARK: - Private

    private struct State {
        var generation: UInt64 = 0
        var pid: pid_t?
        var knowledge: SecureFocusKnowledge = .unknown
        var observerActive = false
        var validUntil: ContinuousClock.Instant?
    }

    private let state = Mutex(State())
}
