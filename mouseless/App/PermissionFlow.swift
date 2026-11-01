import Foundation
import Observation

// MARK: - PermissionStage

enum PermissionStage: Equatable {
    /// Accessibility not trusted yet; keep polling.
    case needsAccessibility
    /// Trusted; the event tap is being (re)created.
    case starting
    /// Runtime running; keyboard control available.
    case ready
    /// Trusted, but tap creation keeps failing (usually Input Monitoring or a stale TCC entry).
    case eventTapUnavailable
}

// MARK: - PermissionFlow

/// Drives first-run and re-grant without a relaunch: poll trust, start the runtime as soon as it is granted,
/// and only surface Input Monitoring help when tap creation fails despite trust.
@MainActor
@Observable
final class PermissionFlow {
    // MARK: - Lifecycle

    init(
        isTrusted: @escaping @MainActor () -> Bool,
        isRuntimeRunning: @escaping @MainActor () -> Bool,
        startRuntime: @escaping @MainActor () async -> MouselessRuntimeStartResult,
        tapFailureThreshold: Int = 2
    ) {
        self.isTrusted = isTrusted
        self.isRuntimeRunning = isRuntimeRunning
        self.startRuntime = startRuntime
        self.tapFailureThreshold = max(1, tapFailureThreshold)
    }

    // MARK: - Internal

    private(set) var stage: PermissionStage = .needsAccessibility

    var isPolling: Bool {
        pollTask != nil
    }

    /// One evaluation step. Safe to call from timers, activation notifications, and the AX-changed observer.
    /// Concurrent callers join the evaluation already in flight, so every caller observes its result.
    func refresh() async {
        if let inFlight {
            await inFlight.value
            return
        }
        let evaluation = Task { @MainActor in await evaluate() }
        inFlight = evaluation
        await evaluation.value
        inFlight = nil
    }

    /// Polls until the runtime is ready or polling is stopped. Only runs while setup UI is visible.
    func startPolling(interval: Duration = .seconds(1)) {
        guard pollTask == nil else {
            return
        }
        pollGeneration &+= 1
        let generation = pollGeneration
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }
                await refresh()
                if stage == .ready {
                    break
                }
                try? await Task.sleep(for: interval)
            }
            if self?.pollGeneration == generation {
                self?.pollTask = nil
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Private

    private let isTrusted: @MainActor () -> Bool
    private let isRuntimeRunning: @MainActor () -> Bool
    private let startRuntime: @MainActor () async -> MouselessRuntimeStartResult
    private let tapFailureThreshold: Int
    private var consecutiveTapFailures = 0
    private var inFlight: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var pollGeneration: UInt64 = 0

    private func evaluate() async {
        if isRuntimeRunning() {
            transition(to: .ready)
            return
        }
        guard isTrusted() else {
            consecutiveTapFailures = 0
            transition(to: .needsAccessibility)
            return
        }

        if stage != .eventTapUnavailable {
            transition(to: .starting)
        }
        switch await startRuntime() {
        case .started,
             .alreadyRunning:
            consecutiveTapFailures = 0
            transition(to: .ready)
        case .failed(.eventTapUnavailable):
            consecutiveTapFailures += 1
            if consecutiveTapFailures >= tapFailureThreshold {
                transition(to: .eventTapUnavailable)
            }
        case .failed(.transitionCancelled):
            // Another transition owns the runtime right now; the next tick re-evaluates.
            break
        }
    }

    private func transition(to newStage: PermissionStage) {
        guard stage != newStage else {
            return
        }
        logInfo(.accessibility, "Permission stage: \(stage) → \(newStage)")
        stage = newStage
    }
}
