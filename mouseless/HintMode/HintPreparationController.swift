import AppKit
import Synchronization

// MARK: - HintPreparationEpoch

/// Observer callbacks revoke commit authority immediately, even before their MainActor task runs.
nonisolated final class HintPreparationEpoch: Sendable {
    // MARK: - Internal

    var value: UInt64 {
        storage.withLock { $0 }
    }

    func advance() {
        storage.withLock { $0 &+= 1 }
    }

    // MARK: - Private

    private let storage = Mutex<UInt64>(0)
}

// MARK: - HintPreparationController

@MainActor
final class HintPreparationController {
    // MARK: - Lifecycle

    init(
        access: any AccessibilityAccessing,
        workspace: any WorkspaceApplicationProviding,
        settings: any SettingsProviding,
        observer: any AccessibilityChangeObserving,
        monitor: (any HintPreparationMonitoring)? = nil,
        delay: Duration = .milliseconds(200)
    ) {
        self.access = access
        self.workspace = workspace
        self.settings = settings
        self.observer = observer
        self.monitor = monitor ?? SystemHintPreparationMonitor()
        self.delay = delay
    }

    // MARK: - Internal

    var onPrepared: ((ScanSnapshot) -> Void)?
    var onInvalidated: ((AccessibilityChange) -> Void)?
    private(set) var lastActivationUsedPreparation = false
    private(set) var ticket: PreparedHintScan?

    var activationIsCurrent: Bool {
        activationEpoch == interactionEpoch.value
    }

    func start() {
        guard !running else {
            return
        }
        running = true
        monitor.start { [weak self] in self?.invalidate() }
        invalidate()
    }

    func stop() {
        running = false
        paused = false
        epoch.advance()
        interactionEpoch.advance()
        monitor.stop()
        cancelPending()
        ticket = nil
        onInvalidated?(.context)
        observationGeneration &+= 1
        let generation = observationGeneration
        observedPID = nil
        launch { [observer, observationToken, access] in
            await observer.stop(token: observationToken, generation: generation)
            await access.releaseHintResources()
        }
    }

    func invalidate(_ change: AccessibilityChange = .context) {
        epoch.advance()
        if change == .context {
            interactionEpoch.advance()
        }
        cancelPending()
        discardTicket()
        onInvalidated?(change)
        schedule()
    }

    func pause() {
        activationEpoch = interactionEpoch.value
        paused = true
        cancelPending()
    }

    func resume() {
        paused = false
        invalidate()
    }

    func scan(_ request: ScanRequest) async throws -> ScanSnapshot {
        let expectedInteraction = activationEpoch ?? interactionEpoch.value
        let expectedPreparation = epoch.value
        lastActivationUsedPreparation = false
        if let ticket {
            if let snapshot = try await access.refreshHints(request, preparation: ticket.token) {
                try checkInteraction(expectedInteraction)
                if epoch.value == expectedPreparation {
                    lastActivationUsedPreparation = true
                    return snapshot
                }
            }
        }
        try checkInteraction(expectedInteraction)
        let snapshot = try await access.scan(request)
        try checkInteraction(expectedInteraction)
        return snapshot
    }

    func drain() async {
        while !tasks.isEmpty {
            for task in Array(tasks.values) {
                await task.value
            }
        }
    }

    // MARK: - Private

    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let settings: any SettingsProviding
    private let observer: any AccessibilityChangeObserving
    private let monitor: any HintPreparationMonitoring
    private let delay: Duration
    private let epoch = HintPreparationEpoch()
    private let interactionEpoch = HintPreparationEpoch()
    private let observationToken = UUID()
    private var observationGeneration: UInt64 = 0
    private var observedPID: pid_t?
    private var activationEpoch: UInt64?
    private var running = false
    private var paused = false
    private var pendingTask: Task<Void, Never>?
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private func schedule() {
        guard running, !paused, settings.hintModeEnabled else {
            return
        }
        let expectedEpoch = epoch.value
        pendingTask = launch { [weak self, delay] in
            do {
                try await Task.sleep(for: delay)
                guard let self else {
                    return
                }
                try checkEpoch(expectedEpoch)
                guard let app = workspace.frontmostApplication(), app.pid != ProcessInfo.processInfo.processIdentifier,
                      await observe(app.pid)
                else {
                    return
                }
                try checkEpoch(expectedEpoch)
                let request = ScanRequestFactory.make(
                    application: app, scope: .hints, settings: settings, generation: expectedEpoch,
                    timeout: .seconds(2)
                )
                guard let prepared = try await access.prepareHints(request) else {
                    return
                }
                guard !Task.isCancelled, epoch.value == expectedEpoch, running, !paused,
                      workspace.frontmostApplication() == app
                else {
                    await access.discardPreparedHints(prepared.token)
                    return
                }
                ticket = prepared
                onPrepared?(prepared.preview)
            } catch { /* A failed speculative preparation leaves activation on the fresh-scan path. */ }
        }
    }

    private func observe(_ pid: pid_t) async -> Bool {
        if observedPID == pid {
            return true
        }
        observationGeneration &+= 1
        let status = await observer.watch(
            token: observationToken, pid: pid, generation: observationGeneration, kind: .hintPreparation
        ) { [weak self, epoch, interactionEpoch] change in
            epoch.advance()
            if change == .context {
                interactionEpoch.advance()
            }
            Task { @MainActor [weak self] in self?.invalidate(change) }
        }
        guard !Task.isCancelled, status == .active else {
            return false
        }
        observedPID = pid
        return true
    }

    private func checkEpoch(_ expected: UInt64) throws {
        guard !Task.isCancelled, epoch.value == expected else {
            throw AccessibilityScanError.cancelled
        }
    }

    private func checkInteraction(_ expected: UInt64) throws {
        guard !Task.isCancelled, interactionEpoch.value == expected else {
            throw AccessibilityScanError.cancelled
        }
    }

    private func discardTicket() {
        guard let ticket else {
            return
        }
        self.ticket = nil
        launch { [access] in await access.discardPreparedHints(ticket.token) }
    }

    private func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
    }

    @discardableResult
    private func launch(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task { [weak self] in
            await operation()
            self?.tasks[id] = nil
        }
        tasks[id] = task
        return task
    }
}
