import Foundation

// MARK: - MauslosRuntimeState

enum MauslosRuntimeState: Equatable {
    case disabled
    case starting
    case running
    case stopping
    case failed(MauslosRuntimeFailure)
}

// MARK: - MauslosRuntimeFailure

enum MauslosRuntimeFailure: Equatable {
    case interactionReleaseFailed
}

// MARK: - MauslosRuntimeStartFailure

enum MauslosRuntimeStartFailure: Equatable {
    case eventTapUnavailable
    case transitionCancelled
}

// MARK: - MauslosRuntimeStartResult

enum MauslosRuntimeStartResult: Equatable {
    case started
    case alreadyRunning
    case failed(MauslosRuntimeStartFailure)
}

// MARK: - MauslosRuntimeStopReason

enum MauslosRuntimeStopReason: Equatable {
    case appDisabled
    case accessibilityPermissionRevoked
    case eventTapFailure
    case appTermination
    case ownerDeinitialized
}

// MARK: - MauslosInputQuiesceResult

enum MauslosInputQuiesceResult: Equatable {
    case quiesced
    case interactionReleaseFailed
}

// MARK: - MauslosRuntimeStopResult

enum MauslosRuntimeStopResult: Equatable {
    case stopped
    case alreadyDisabled
    case failed(MauslosRuntimeFailure)
}

// MARK: - MauslosInputControlling

@MainActor
protocol MauslosInputControlling: AnyObject {
    func start() -> Bool
    func quiesce(reason: MauslosRuntimeStopReason) -> MauslosInputQuiesceResult
    func drain() async
    func settingsDidChange() async
    func cancelActiveInteractionForSleep()
}

extension MauslosInputControlling {
    func settingsDidChange() async {}
    func cancelActiveInteractionForSleep() {}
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

// MARK: - MauslosRuntime

/// Sole owner of the enabled Mauslos resource graph.
@MainActor
final class MauslosRuntime {
    // MARK: - Lifecycle

    init(
        makeInput: @escaping @MainActor () -> any MauslosInputControlling,
        presentation: any RuntimePresenting
    ) {
        self.makeInput = makeInput
        self.presentation = presentation
    }

    deinit {
        MainActor.assumeIsolated {
            quiesceForOwnerDeinitialization()
        }
    }

    // MARK: - Internal

    var onStateChange: ((MauslosRuntimeState) -> Void)?

    private(set) var state: MauslosRuntimeState = .disabled {
        didSet {
            guard state != oldValue else {
                return
            }
            onStateChange?(state)
        }
    }

    func start() async -> MauslosRuntimeStartResult {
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
    func stop(reason: MauslosRuntimeStopReason) async -> MauslosRuntimeStopResult {
        if let stopTask {
            return await stopTask.task.value
        }
        guard state != .disabled else {
            return .alreadyDisabled
        }

        state = .stopping
        generation &+= 1
        let expectedGeneration = generation
        let currentInput = input
        let inputResult = currentInput?.quiesce(reason: reason) ?? .quiesced
        presentation.hide()

        let stopID = UUID()
        let task = Task { @MainActor [weak self, currentInput] in
            guard let self else {
                return MauslosRuntimeStopResult.alreadyDisabled
            }
            return await drainAndFinishStop(
                currentInput: currentInput,
                inputResult: inputResult,
                generation: expectedGeneration
            )
        }
        stopTask = (stopID, task)
        let result = await task.value
        if stopTask?.id == stopID {
            stopTask = nil
        }
        return result
    }

    func quiesceForTermination() {
        guard state != .disabled, state != .stopping else {
            return
        }
        state = .stopping
        generation &+= 1
        _ = input?.quiesce(reason: .appTermination)
        presentation.hide()
    }

    func quiesceForOwnerDeinitialization() {
        guard state != .disabled, state != .stopping else {
            return
        }
        state = .stopping
        generation &+= 1
        _ = input?.quiesce(reason: .ownerDeinitialized)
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

    func settingsDidChange() async {
        guard state == .running else {
            return
        }
        await input?.settingsDidChange()
        presentation.refresh()
    }

    func logAction(_ action: String, keyCode: UInt16) {
        guard state == .running else {
            return
        }
        presentation.logAction(action, keyCode: keyCode)
    }

    // MARK: - Private

    private let makeInput: @MainActor () -> any MauslosInputControlling
    private let presentation: any RuntimePresenting
    private var input: (any MauslosInputControlling)?
    private var stopTask: (id: UUID, task: Task<MauslosRuntimeStopResult, Never>)?
    private var generation: UInt64 = 0

    private func drainAndFinishStop(
        currentInput: (any MauslosInputControlling)?,
        inputResult: MauslosInputQuiesceResult,
        generation expectedGeneration: UInt64
    )
        async -> MauslosRuntimeStopResult {
        await currentInput?.drain()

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

    private func isStarting(generation expectedGeneration: UInt64) -> Bool {
        generation == expectedGeneration && state == .starting
    }

    private func rollback(
        candidate: any MauslosInputControlling,
        generation expectedGeneration: UInt64,
        failure _: MauslosRuntimeStartFailure
    )
        async {
        guard generation == expectedGeneration else {
            return
        }
        state = .stopping
        generation &+= 1
        let rollbackGeneration = generation
        let inputResult = candidate.quiesce(reason: .eventTapFailure)
        presentation.hide()
        await candidate.drain()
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
