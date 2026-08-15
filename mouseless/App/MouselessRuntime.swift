import Foundation

// MARK: - MouselessRuntimeState

enum MouselessRuntimeState: Equatable {
    case disabled
    case starting
    case running
    case stopping
    case failed(MouselessRuntimeFailure)
}

// MARK: - MouselessRuntimeFailure

enum MouselessRuntimeFailure: Equatable {
    case interactionReleaseFailed
}

// MARK: - MouselessRuntimeStartFailure

enum MouselessRuntimeStartFailure: Equatable {
    case cacheUnavailable
    case eventTapUnavailable
    case transitionCancelled
}

// MARK: - MouselessRuntimeStartResult

enum MouselessRuntimeStartResult: Equatable {
    case started
    case alreadyRunning
    case failed(MouselessRuntimeStartFailure)
}

// MARK: - MouselessRuntimeStopReason

enum MouselessRuntimeStopReason: Equatable {
    case appDisabled
    case accessibilityPermissionRevoked
    case eventTapFailure
    case appTermination
    case ownerDeinitialized
}

// MARK: - MouselessInputQuiesceResult

enum MouselessInputQuiesceResult: Equatable {
    case quiesced
    case interactionReleaseFailed
}

// MARK: - MouselessRuntimeStopResult

enum MouselessRuntimeStopResult: Equatable {
    case stopped
    case alreadyDisabled
    case failed(MouselessRuntimeFailure)
}

// MARK: - MouselessInputControlling

@MainActor
protocol MouselessInputControlling: AnyObject {
    func start() -> Bool
    func quiesce(reason: MouselessRuntimeStopReason) -> MouselessInputQuiesceResult
    func drain() async
    func cancelActiveInteractionForSleep()
}

extension MouselessInputControlling {
    func cancelActiveInteractionForSleep() {}
}

// MARK: - RuntimeCacheControlling

@MainActor
protocol RuntimeCacheControlling: AnyObject {
    func start() async throws
    func quiesce()
    func drain() async
}

// MARK: - RuntimePresenting

@MainActor
protocol RuntimePresenting: AnyObject {
    func show()
    func hide()
    func refresh()
    func logAction(_ action: String, keyCode: UInt16)
}

extension RuntimePresenting {
    func refresh() {}
    func logAction(_: String, keyCode _: UInt16) {}
}

// MARK: - MouselessRuntime

/// Sole owner of the enabled Mouseless resource graph.
@MainActor
final class MouselessRuntime {
    // MARK: - Lifecycle

    init(
        makeInput: @escaping @MainActor () -> any MouselessInputControlling,
        cache: any RuntimeCacheControlling,
        presentation: any RuntimePresenting
    ) {
        self.makeInput = makeInput
        self.cache = cache
        self.presentation = presentation
    }

    // MARK: - Internal

    var onStateChange: ((MouselessRuntimeState) -> Void)?

    private(set) var state: MouselessRuntimeState = .disabled {
        didSet {
            guard state != oldValue else {
                return
            }
            onStateChange?(state)
        }
    }

    func start() async -> MouselessRuntimeStartResult {
        switch state {
        case .running:
            return .alreadyRunning
        case .starting,
             .stopping,
             .failed:
            return .failed(.transitionCancelled)
        case .disabled:
            break
        }

        state = .starting
        generation &+= 1
        let expectedGeneration = generation
        let candidate = makeInput()
        input = candidate

        do {
            try await cache.start()
        } catch {
            await rollback(candidate: candidate, generation: expectedGeneration, failure: .cacheUnavailable)
            return .failed(.cacheUnavailable)
        }

        guard isStarting(generation: expectedGeneration) else {
            await rollback(candidate: candidate, generation: expectedGeneration, failure: .transitionCancelled)
            return .failed(.transitionCancelled)
        }
        guard candidate.start() else {
            await rollback(candidate: candidate, generation: expectedGeneration, failure: .eventTapUnavailable)
            return .failed(.eventTapUnavailable)
        }
        guard isStarting(generation: expectedGeneration) else {
            await rollback(candidate: candidate, generation: expectedGeneration, failure: .transitionCancelled)
            return .failed(.transitionCancelled)
        }

        presentation.show()
        state = .running
        return .started
    }

    @discardableResult
    func stop(reason: MouselessRuntimeStopReason) async -> MouselessRuntimeStopResult {
        guard state != .disabled else {
            return .alreadyDisabled
        }

        state = .stopping
        generation &+= 1
        let expectedGeneration = generation
        let currentInput = input

        let inputResult = currentInput?.quiesce(reason: reason) ?? .quiesced
        cache.quiesce()
        presentation.hide()

        await currentInput?.drain()
        await cache.drain()

        guard generation == expectedGeneration, state == .stopping else {
            return .failed(.interactionReleaseFailed)
        }
        guard inputResult == .quiesced else {
            state = .failed(.interactionReleaseFailed)
            return .failed(.interactionReleaseFailed)
        }
        input = nil
        state = .disabled
        return .stopped
    }

    func quiesceForTermination() {
        guard state != .disabled else {
            return
        }
        state = .stopping
        generation &+= 1
        _ = input?.quiesce(reason: .appTermination)
        cache.quiesce()
        presentation.hide()
    }

    func handleSystemSleep() {
        input?.cancelActiveInteractionForSleep()
    }

    func refreshPresentation() {
        guard state == .running else {
            return
        }
        presentation.refresh()
    }

    func logAction(_ action: String, keyCode: UInt16) {
        guard state == .running else {
            return
        }
        presentation.logAction(action, keyCode: keyCode)
    }

    // MARK: - Private

    private let makeInput: @MainActor () -> any MouselessInputControlling
    private let cache: any RuntimeCacheControlling
    private let presentation: any RuntimePresenting
    private var input: (any MouselessInputControlling)?
    private var generation: UInt64 = 0

    private func isStarting(generation expectedGeneration: UInt64) -> Bool {
        generation == expectedGeneration && state == .starting
    }

    private func rollback(
        candidate: any MouselessInputControlling,
        generation expectedGeneration: UInt64,
        failure _: MouselessRuntimeStartFailure
    )
        async {
        guard generation == expectedGeneration else {
            return
        }
        state = .stopping
        generation &+= 1
        let rollbackGeneration = generation
        let inputResult = candidate.quiesce(reason: .eventTapFailure)
        cache.quiesce()
        presentation.hide()
        await candidate.drain()
        await cache.drain()
        guard generation == rollbackGeneration else {
            return
        }
        if inputResult == .quiesced {
            input = nil
            state = .disabled
        } else {
            state = .failed(.interactionReleaseFailed)
        }
    }
}
