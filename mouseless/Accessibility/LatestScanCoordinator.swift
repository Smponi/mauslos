import Foundation

/// MainActor lifecycle seam for all scan callers. A task can finish after cancellation,
/// but it cannot commit unless both PID and generation are still current.
@MainActor
final class LatestScanCoordinator {
    // MARK: - Internal

    typealias MakeRequest = @MainActor (UInt64) -> ScanRequest
    typealias Scan = @Sendable (ScanRequest) async throws -> ScanSnapshot
    typealias Commit = @MainActor (ScanSnapshot) -> Void

    @discardableResult
    func start(
        pid: pid_t,
        makeRequest: MakeRequest,
        scan: @escaping Scan,
        commit: @escaping Commit
    )
        -> Task<Void, Never> {
        generation &+= 1
        let expectedGeneration = generation
        currentPID = pid
        task?.cancel()
        let request = makeRequest(expectedGeneration)

        guard request.pid == pid, request.generation == expectedGeneration else {
            logError(.accessibility, "Rejected mismatched accessibility scan request")
            let rejectedTask = Task<Void, Never> {}
            task = rejectedTask
            return rejectedTask
        }

        let newTask = Task { [weak self] in
            do {
                let snapshot = try await scan(request)
                guard !Task.isCancelled,
                      let self,
                      currentPID == snapshot.pid,
                      currentPID == pid,
                      generation == snapshot.generation,
                      generation == expectedGeneration
                else {
                    AccessibilityScanInstrumentation.staleDiscarded()
                    logDebug(.accessibility, "Discarded stale accessibility scan")
                    return
                }
                commit(snapshot)
                task = nil
            } catch {
                if !Task.isCancelled {
                    logDebug(.accessibility, "Accessibility scan ended without a commit")
                }
                if let self, generation == expectedGeneration {
                    task = nil
                }
            }
        }
        task = newTask
        return newTask
    }

    func cancel() {
        let hadPendingTask = task != nil
        generation &+= 1
        currentPID = nil
        task?.cancel()
        task = nil
        if hadPendingTask {
            AccessibilityScanInstrumentation.cancellationRequested()
            logDebug(.accessibility, "Cancelled pending accessibility scan commit")
        }
    }

    // MARK: - Private

    private var generation: UInt64 = 0
    private var currentPID: pid_t?
    private var task: Task<Void, Never>?
}
