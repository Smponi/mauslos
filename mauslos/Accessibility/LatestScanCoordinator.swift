import Foundation

/// MainActor lifecycle seam for all scan callers. A task can finish after cancellation,
/// but it cannot commit unless both PID and generation are still current.
@MainActor
final class LatestScanCoordinator {
    // MARK: - Internal

    typealias MakeRequest = @MainActor (UInt64) -> ScanRequest
    typealias Scan = @Sendable (ScanRequest) async throws -> ScanSnapshot
    typealias Updates = @Sendable (ScanRequest) -> AccessibilityScanStream
    typealias Commit = @MainActor (ScanSnapshot) -> Void

    @discardableResult
    func start(
        pid: pid_t,
        makeRequest: MakeRequest,
        scan: @escaping Scan,
        commit: @escaping Commit,
        failure: (@MainActor () -> Void)? = nil
    )
        -> Task<Void, Never> {
        startUpdates(pid: pid, makeRequest: makeRequest, updates: { request in
            AccessibilityScanStream { publish in try await publish(scan(request)) }
        }, commit: commit, failure: failure)
    }

    @discardableResult
    func startUpdates(
        pid: pid_t,
        makeRequest: MakeRequest,
        updates: @escaping Updates,
        commit: @escaping Commit,
        failure: (@MainActor () -> Void)? = nil
    )
        -> Task<Void, Never> {
        generation &+= 1
        let expectedGeneration = generation
        currentPID = pid
        cancelCurrentTask()
        let request = makeRequest(expectedGeneration)

        guard request.pid == pid, request.generation == expectedGeneration else {
            logError(.accessibility, "Rejected mismatched accessibility scan request")
            return Task<Void, Never> {}
        }

        let taskID = UUID()
        let newTask = Task { [weak self] in
            defer {
                self?.tasks[taskID] = nil
                if self?.currentTaskID == taskID {
                    self?.currentTaskID = nil
                }
            }
            let subscription = updates(request)
            do {
                for try await snapshot in subscription.updates {
                    guard !Task.isCancelled,
                          let self,
                          currentPID == snapshot.pid,
                          currentPID == pid,
                          generation == snapshot.generation,
                          generation == expectedGeneration
                    else {
                        AccessibilityScanInstrumentation.staleDiscarded()
                        logDebug(.accessibility, "Discarded stale accessibility scan")
                        break
                    }
                    commit(snapshot)
                }
            } catch {
                if !Task.isCancelled, let self, generation == expectedGeneration, currentPID == pid {
                    logDebug(.accessibility, "Accessibility scan ended without a commit")
                    failure?()
                }
            }
            subscription.producer.cancel()
            await subscription.producer.value
        }
        tasks[taskID] = newTask
        currentTaskID = taskID
        return newTask
    }

    func cancel() {
        let hadPendingTask = currentTaskID != nil
        generation &+= 1
        currentPID = nil
        cancelCurrentTask()
        if hadPendingTask {
            AccessibilityScanInstrumentation.cancellationRequested()
            logDebug(.accessibility, "Cancelled pending accessibility scan commit")
        }
    }

    /// Joins every scan which was running when lifecycle quiesce requested cancellation.
    func drain() async {
        while !tasks.isEmpty {
            let pending = Array(tasks.values)
            for task in pending {
                await task.value
            }
        }
    }

    // MARK: - Private

    private var generation: UInt64 = 0
    private var currentPID: pid_t?
    private var currentTaskID: UUID?
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private func cancelCurrentTask() {
        guard let currentTaskID else {
            return
        }
        tasks[currentTaskID]?.cancel()
        self.currentTaskID = nil
    }
}
