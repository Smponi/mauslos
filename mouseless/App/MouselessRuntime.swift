import Foundation

// MARK: - Runtime state

enum MouselessRuntimeState: Equatable {
    case disabled
    case starting
    case running
    case stopping
}

enum MouselessRuntimeStartFailure: Equatable {
    case cacheUnavailable
    case eventTapUnavailable
    case transitionCancelled
}

enum MouselessRuntimeStartResult: Equatable {
    case started
    case alreadyRunning
    case failed(MouselessRuntimeStartFailure)
}

enum MouselessRuntimeStopReason: Equatable {
    case appDisabled
    case accessibilityPermissionRevoked
    case eventTapFailure
    case appTermination
    case ownerDeinitialized
}

// MARK: - Internal lifecycle seams

@MainActor
protocol MouselessInputControlling: AnyObject {
    func start() -> Bool
    func quiesce(reason: MouselessRuntimeStopReason)
    func drain() async
}

@MainActor
protocol RuntimeCacheControlling: AnyObject {
    func start() async throws
    func quiesce()
    func drain() async
}

@MainActor
protocol RuntimePresenting: AnyObject {
    func show()
    func hide()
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

    private(set) var state: MouselessRuntimeState = .disabled

    func start() async -> MouselessRuntimeStartResult {
        switch state {
        case .running:
            return .alreadyRunning
        case .starting,
             .stopping:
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

    func stop(reason: MouselessRuntimeStopReason) async {
        guard state != .disabled else {
            return
        }

        state = .stopping
        generation &+= 1
        let expectedGeneration = generation
        let currentInput = input

        currentInput?.quiesce(reason: reason)
        cache.quiesce()
        presentation.hide()

        await currentInput?.drain()
        await cache.drain()

        guard generation == expectedGeneration, state == .stopping else {
            return
        }
        input = nil
        state = .disabled
    }

    func quiesceForTermination() {
        guard state != .disabled else {
            return
        }
        state = .stopping
        generation &+= 1
        input?.quiesce(reason: .appTermination)
        cache.quiesce()
        presentation.hide()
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
    ) async {
        guard generation == expectedGeneration else {
            return
        }
        state = .stopping
        generation &+= 1
        let rollbackGeneration = generation
        candidate.quiesce(reason: .eventTapFailure)
        cache.quiesce()
        presentation.hide()
        await candidate.drain()
        await cache.drain()
        guard generation == rollbackGeneration else {
            return
        }
        input = nil
        state = .disabled
    }
}
