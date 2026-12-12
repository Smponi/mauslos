import Darwin
import Dispatch
import Foundation

// MARK: - ActionSearchRequest

nonisolated struct ActionSearchRequest: Equatable, Sendable {
    let dataGeneration: UInt64
    let queryGeneration: UInt64
    let query: String
}

// MARK: - ActionSearchMetrics

nonisolated struct ActionSearchMetrics: Equatable, Sendable {
    let candidateCount: Int
    let normalizedFieldCount: Int
    let normalizedCharacterCount: Int
    let evaluatedCandidateCount: Int
    let matchedCandidateCount: Int
    let retainedMatchCount: Int
    let materializedMatchCount: Int
    let rankingComparisonCount: Int
    let mainThreadIndexPreparationCount: Int
    let mainThreadEvaluationCount: Int
}

// MARK: - ActionSearchResponse

nonisolated struct ActionSearchResponse: Sendable {
    let request: ActionSearchRequest
    let matches: [FuzzyMatch]
    let metrics: ActionSearchMetrics
}

// MARK: - ActionSearchWorker

/// Owns the immutable normalized Action index and all matching/ranking work.
actor ActionSearchWorker {
    // MARK: - Lifecycle

    init() {
        executor = DispatchSerialQueue(
            label: "com.smponi.mauslos.action-search",
            qos: .userInitiated
        )
    }

    init(executor: DispatchSerialQueue) {
        self.executor = executor
    }

    // MARK: - Internal

    nonisolated let executor: DispatchSerialQueue

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    func replaceItems(_ items: [ActionItem], dataGeneration: UInt64) {
        var normalizedFieldCount = 0
        var normalizedCharacterCount = 0
        indexedItems = items.enumerated().map { index, item in
            let title = Array(item.title.lowercased())
            let description = item.description.map { Array($0.lowercased()) } ?? []
            let breadcrumb = item.breadcrumb.isEmpty ? [] : Array(item.breadcrumbText.lowercased())
            normalizedFieldCount += 1 + (description.isEmpty ? 0 : 1) + (breadcrumb.isEmpty ? 0 : 1)
            normalizedCharacterCount += title.count + description.count + breadcrumb.count
            return ActionSearchIndexedItem(
                item: item,
                sourceIndex: index,
                title: title,
                description: description,
                breadcrumb: breadcrumb
            )
        }
        indexMetrics = IndexMetrics(
            fieldCount: normalizedFieldCount,
            characterCount: normalizedCharacterCount,
            mainThreadPreparationCount: Self.isMainThread ? items.count : 0
        )
        self.dataGeneration = dataGeneration
        latestQueryGeneration = 0
    }

    func search(_ request: ActionSearchRequest) async -> ActionSearchResponse? {
        guard request.dataGeneration == dataGeneration,
              request.queryGeneration >= latestQueryGeneration
        else {
            return nil
        }
        latestQueryGeneration = request.queryGeneration
        let signpostID = ActionSearchInstrumentation.begin(candidateCount: indexedItems.count)
        let response = await performSearch(request)
        if let response {
            ActionSearchInstrumentation.complete(response.metrics, signpostID: signpostID)
        } else {
            ActionSearchInstrumentation.discarded(
                signpostID: signpostID,
                cancelled: Task.isCancelled
            )
        }
        return response
    }

    // MARK: - Private

    private struct IndexMetrics {
        static let empty = IndexMetrics(fieldCount: 0, characterCount: 0, mainThreadPreparationCount: 0)

        let fieldCount: Int
        let characterCount: Int
        let mainThreadPreparationCount: Int
    }

    private static var isMainThread: Bool {
        pthread_main_np() != 0
    }

    private let resultLimit = 100
    private let cancellationStride = 32
    private var indexedItems: [ActionSearchIndexedItem] = []
    private var indexMetrics = IndexMetrics.empty
    private var dataGeneration: UInt64 = 0
    private var latestQueryGeneration: UInt64 = 0

    private func performSearch(_ request: ActionSearchRequest) async -> ActionSearchResponse? {
        if request.query.isEmpty {
            return emptyQueryResponse(request)
        }
        return await matchedQueryResponse(request)
    }

    private func matchedQueryResponse(_ request: ActionSearchRequest) async -> ActionSearchResponse? {
        let query = Array(request.query.lowercased())
        var ranking = ActionSearchTopMatches(limit: resultLimit)
        var evaluatedCandidateCount = 0
        var matchedCandidateCount = 0
        var mainThreadEvaluationCount = 0

        for (offset, indexedItem) in indexedItems.enumerated() {
            guard !Task.isCancelled, request.queryGeneration == latestQueryGeneration else {
                return nil
            }
            if offset.isMultiple(of: cancellationStride) {
                await Task.yield()
                guard !Task.isCancelled, request.queryGeneration == latestQueryGeneration else {
                    return nil
                }
            }
            evaluatedCandidateCount += 1
            if Self.isMainThread {
                mainThreadEvaluationCount += 1
            }
            guard let candidate = rankedCandidate(for: indexedItem, query: query) else {
                continue
            }
            matchedCandidateCount += 1
            ranking.insert(candidate)
        }

        guard !Task.isCancelled, request.queryGeneration == latestQueryGeneration else {
            return nil
        }
        let matches = ranking.sorted().map { materialize($0, query: query) }
        return ActionSearchResponse(
            request: request,
            matches: matches,
            metrics: metrics(
                evaluated: evaluatedCandidateCount,
                matched: matchedCandidateCount,
                retained: ranking.count,
                materialized: matches.count,
                comparisons: ranking.comparisonCount,
                mainThreadEvaluations: mainThreadEvaluationCount
            )
        )
    }

    private func emptyQueryResponse(_ request: ActionSearchRequest) -> ActionSearchResponse {
        var ordered: [ActionSearchIndexedItem] = []
        ordered.reserveCapacity(min(resultLimit, indexedItems.count))
        appendItems(source: .menu, to: &ordered)
        appendItems(source: .hint, to: &ordered)
        let matches = ordered.map { indexed in
            FuzzyMatch(
                item: indexed.item,
                score: 0,
                matchedIndices: [],
                matchedDescriptionIndices: []
            )
        }
        return ActionSearchResponse(
            request: request,
            matches: matches,
            metrics: metrics(
                evaluated: 0,
                matched: indexedItems.count,
                retained: matches.count,
                materialized: matches.count,
                comparisons: 0,
                mainThreadEvaluations: 0
            )
        )
    }

    private func appendItems(source: ActionSource, to ordered: inout [ActionSearchIndexedItem]) {
        for item in indexedItems where item.item.source == source && ordered.count < resultLimit {
            ordered.append(item)
        }
    }

    private func rankedCandidate(
        for item: ActionSearchIndexedItem,
        query: [Character]
    )
        -> ActionSearchRankedCandidate? {
        let titleScore = fuzzyScore(query: query, target: item.title, collectIndices: false).map(\.score)
        let descriptionScore = item.description.isEmpty
            ? nil
            : fuzzyScore(query: query, target: item.description, collectIndices: false)?.score
        let breadcrumbScore = item.breadcrumb.isEmpty
            ? nil
            : fuzzyScore(query: query, target: item.breadcrumb, collectIndices: false)?.score

        var bestScore = 0
        var field: ActionSearchMatchedField?
        if let titleScore {
            bestScore = titleScore
            field = .title
        }
        if let descriptionScore, descriptionScore > bestScore {
            bestScore = descriptionScore
            field = .description
        }
        if let breadcrumbScore, breadcrumbScore / 2 > bestScore {
            bestScore = breadcrumbScore / 2
            field = .breadcrumb
        }
        guard bestScore > 0 || titleScore != nil || descriptionScore != nil,
              let field
        else {
            return nil
        }
        return ActionSearchRankedCandidate(indexedItem: item, score: bestScore, field: field)
    }

    private func materialize(_ candidate: ActionSearchRankedCandidate, query: [Character]) -> FuzzyMatch {
        let titleIndices = candidate.field == .title
            ? fuzzyScore(query: query, target: candidate.indexedItem.title, collectIndices: true)?.indices ?? []
            : []
        let descriptionIndices = candidate.field == .description
            ? fuzzyScore(query: query, target: candidate.indexedItem.description, collectIndices: true)?.indices ?? []
            : []
        return FuzzyMatch(
            item: candidate.indexedItem.item,
            score: candidate.score,
            matchedIndices: titleIndices,
            matchedDescriptionIndices: descriptionIndices
        )
    }

    private func fuzzyScore(
        query: [Character],
        target: [Character],
        collectIndices: Bool
    )
        -> (score: Int, indices: [Int])? {
        var score = 0
        var matchedIndices: [Int] = []
        if collectIndices {
            matchedIndices.reserveCapacity(query.count)
        }
        var queryIndex = 0
        var previousMatchIndex: Int?
        var firstMatchIndex: Int?
        var lastMatchIndex: Int?
        var matchCount = 0

        for targetIndex in target.indices {
            guard queryIndex < query.count else {
                break
            }
            guard query[queryIndex] == target[targetIndex] else {
                continue
            }
            if collectIndices {
                matchedIndices.append(targetIndex)
            }
            firstMatchIndex = firstMatchIndex ?? targetIndex
            lastMatchIndex = targetIndex
            matchCount += 1
            if let previousMatchIndex, targetIndex == previousMatchIndex + 1 {
                score += 15
            }
            if targetIndex == 0 {
                score += 20
            } else if isWordBoundary(target[targetIndex - 1]) {
                score += 10
            }
            score += 5
            previousMatchIndex = targetIndex
            queryIndex += 1
        }

        guard queryIndex == query.count else {
            return nil
        }
        if matchCount > 1,
           let firstMatchIndex,
           let lastMatchIndex {
            score -= lastMatchIndex - firstMatchIndex - (matchCount - 1)
        }
        score += max(0, 30 - target.count)
        return (score, matchedIndices)
    }

    private func isWordBoundary(_ character: Character) -> Bool {
        character == " " || character == "-" || character == "_"
    }

    private func metrics(
        evaluated: Int,
        matched: Int,
        retained: Int,
        materialized: Int,
        comparisons: Int,
        mainThreadEvaluations: Int
    )
        -> ActionSearchMetrics {
        ActionSearchMetrics(
            candidateCount: indexedItems.count,
            normalizedFieldCount: indexMetrics.fieldCount,
            normalizedCharacterCount: indexMetrics.characterCount,
            evaluatedCandidateCount: evaluated,
            matchedCandidateCount: matched,
            retainedMatchCount: retained,
            materializedMatchCount: materialized,
            rankingComparisonCount: comparisons,
            mainThreadIndexPreparationCount: indexMetrics.mainThreadPreparationCount,
            mainThreadEvaluationCount: mainThreadEvaluations
        )
    }
}
