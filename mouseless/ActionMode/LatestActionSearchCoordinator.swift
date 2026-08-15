import Foundation

// MARK: - LatestActionSearchMetrics

nonisolated struct LatestActionSearchMetrics: Equatable, Sendable {
    var startedQueries = 0
    var cancellationRequests = 0
    var staleResponses = 0
    var committedResponses = 0
}

// MARK: - LatestActionSearchCoordinator

/// MainActor lifecycle and commit seam. Matching stays behind the injected worker operations.
@MainActor
final class LatestActionSearchCoordinator {
    // MARK: - Lifecycle

    convenience init() {
        let worker = ActionSearchWorker()
        self.init(
            prepare: { await worker.replaceItems($0, dataGeneration: $1) },
            search: { await worker.search($0) }
        )
    }

    init(
        prepare: @escaping Prepare,
        search: @escaping Search
    ) {
        self.prepare = prepare
        self.search = search
    }

    // MARK: - Internal

    typealias Prepare = @Sendable ([ActionItem], UInt64) async -> Void
    typealias Search = @Sendable (ActionSearchRequest) async -> ActionSearchResponse?
    typealias Commit = @MainActor (ActionSearchResponse) -> Void

    private(set) var metrics = LatestActionSearchMetrics()

    func replaceItems(_ items: [ActionItem], query: String, commit: @escaping Commit) {
        dataGeneration &+= 1
        queryGeneration &+= 1
        cancelAllTasks()
        indexIsReady = false
        pendingQuery = query
        pendingCommit = commit

        let expectedDataGeneration = dataGeneration
        let taskID = UUID()
        let task = Task { [weak self, prepare] in
            await prepare(items, expectedDataGeneration)
            guard let self else {
                return
            }
            defer { finishTask(taskID) }
            guard !Task.isCancelled, dataGeneration == expectedDataGeneration else {
                recordStaleUnlessCancelled()
                return
            }
            indexIsReady = true
            startPendingSearch()
        }
        tasks[taskID] = task
        preparationTaskID = taskID
    }

    func updateQuery(_ query: String, commit: @escaping Commit) {
        stageQuery(query, commit: commit)
        startPendingQuery()
    }

    func stageQuery(_ query: String, commit: @escaping Commit) {
        queryGeneration &+= 1
        pendingQuery = query
        pendingCommit = commit
        cancelSearchTask()
    }

    func startPendingQuery() {
        startPendingSearch()
    }

    func cancel() {
        dataGeneration &+= 1
        queryGeneration &+= 1
        indexIsReady = false
        pendingQuery = nil
        pendingCommit = nil
        cancelAllTasks()
    }

    func drain() async {
        while !tasks.isEmpty {
            let pending = Array(tasks.values)
            for task in pending {
                await task.value
            }
        }
    }

    // MARK: - Private

    private let prepare: Prepare
    private let search: Search
    private var dataGeneration: UInt64 = 0
    private var queryGeneration: UInt64 = 0
    private var indexIsReady = false
    private var pendingQuery: String?
    private var pendingCommit: Commit?
    private var preparationTaskID: UUID?
    private var searchTaskID: UUID?
    private var lastStartedDataGeneration: UInt64?
    private var lastStartedQueryGeneration: UInt64?
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private func startPendingSearch() {
        guard indexIsReady,
              let pendingQuery,
              let pendingCommit,
              lastStartedDataGeneration != dataGeneration || lastStartedQueryGeneration != queryGeneration
        else {
            return
        }
        let request = ActionSearchRequest(
            dataGeneration: dataGeneration,
            queryGeneration: queryGeneration,
            query: pendingQuery
        )
        let expectedDataGeneration = dataGeneration
        let expectedQueryGeneration = queryGeneration
        let taskID = UUID()
        lastStartedDataGeneration = expectedDataGeneration
        lastStartedQueryGeneration = expectedQueryGeneration
        metrics.startedQueries += 1
        let task = Task { [weak self, search] in
            let response = await search(request)
            guard let self else {
                return
            }
            defer { finishTask(taskID) }
            guard !Task.isCancelled,
                  dataGeneration == expectedDataGeneration,
                  queryGeneration == expectedQueryGeneration,
                  response?.request.dataGeneration == expectedDataGeneration,
                  response?.request.queryGeneration == expectedQueryGeneration,
                  let response
            else {
                recordStaleUnlessCancelled()
                return
            }
            metrics.committedResponses += 1
            pendingCommit(response)
        }
        tasks[taskID] = task
        searchTaskID = taskID
    }

    private func cancelSearchTask() {
        guard let searchTaskID else {
            return
        }
        tasks[searchTaskID]?.cancel()
        metrics.cancellationRequests += 1
        self.searchTaskID = nil
    }

    private func cancelAllTasks() {
        let activeTaskCount = tasks.values.reduce(into: 0) { count, task in
            guard !task.isCancelled else {
                return
            }
            task.cancel()
            count += 1
        }
        metrics.cancellationRequests += activeTaskCount
        preparationTaskID = nil
        searchTaskID = nil
    }

    private func finishTask(_ taskID: UUID) {
        tasks[taskID] = nil
        if preparationTaskID == taskID {
            preparationTaskID = nil
        }
        if searchTaskID == taskID {
            searchTaskID = nil
        }
    }

    private func recordStaleUnlessCancelled() {
        if !Task.isCancelled {
            metrics.staleResponses += 1
        }
    }
}
