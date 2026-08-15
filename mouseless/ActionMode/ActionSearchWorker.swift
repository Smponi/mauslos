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
            label: "com.phil.mouseless.action-search",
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
            return IndexedItem(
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

        if request.query.isEmpty {
            return emptyQueryResponse(request)
        }

        let query = Array(request.query.lowercased())
        var ranking = TopMatches(limit: resultLimit)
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

    // MARK: - Private

    private enum MatchedField {
        case title
        case description
        case breadcrumb
    }

    private struct IndexedItem {
        let item: ActionItem
        let sourceIndex: Int
        let title: [Character]
        let description: [Character]
        let breadcrumb: [Character]
    }

    private struct RankedCandidate {
        let indexedItem: IndexedItem
        let score: Int
        let field: MatchedField
    }

    private struct IndexMetrics {
        static let empty = IndexMetrics(fieldCount: 0, characterCount: 0, mainThreadPreparationCount: 0)

        let fieldCount: Int
        let characterCount: Int
        let mainThreadPreparationCount: Int
    }

    private struct TopMatches {
        // MARK: - Lifecycle

        init(limit: Int) {
            self.limit = limit
        }

        // MARK: - Internal

        private(set) var comparisonCount = 0

        var count: Int {
            heap.count
        }

        mutating func insert(_ candidate: RankedCandidate) {
            guard limit > 0 else {
                return
            }
            guard heap.count == limit else {
                heap.append(candidate)
                siftUp(from: heap.count - 1)
                return
            }
            guard isBetter(candidate, than: heap[0]) else {
                return
            }
            heap[0] = candidate
            siftDown(from: 0)
        }

        mutating func sorted() -> [RankedCandidate] {
            heap.sorted { lhs, rhs in
                comparisonCount += 1
                return ActionSearchWorker.isBetter(lhs, than: rhs)
            }
        }

        // MARK: - Private

        private let limit: Int
        private var heap: [RankedCandidate] = []

        private mutating func siftUp(from startIndex: Int) {
            var child = startIndex
            while child > 0 {
                let parent = (child - 1) / 2
                guard isWorse(heap[child], than: heap[parent]) else {
                    return
                }
                heap.swapAt(child, parent)
                child = parent
            }
        }

        private mutating func siftDown(from startIndex: Int) {
            var parent = startIndex
            while true {
                let left = parent * 2 + 1
                guard left < heap.count else {
                    return
                }
                let right = left + 1
                var worst = left
                if right < heap.count, isWorse(heap[right], than: heap[left]) {
                    worst = right
                }
                guard isWorse(heap[worst], than: heap[parent]) else {
                    return
                }
                heap.swapAt(parent, worst)
                parent = worst
            }
        }

        private mutating func isBetter(_ lhs: RankedCandidate, than rhs: RankedCandidate) -> Bool {
            comparisonCount += 1
            return ActionSearchWorker.isBetter(lhs, than: rhs)
        }

        private mutating func isWorse(_ lhs: RankedCandidate, than rhs: RankedCandidate) -> Bool {
            comparisonCount += 1
            return ActionSearchWorker.isBetter(rhs, than: lhs)
        }
    }

    private static var isMainThread: Bool {
        pthread_main_np() != 0
    }

    private let resultLimit = 100
    private let cancellationStride = 32
    private var indexedItems: [IndexedItem] = []
    private var indexMetrics = IndexMetrics.empty
    private var dataGeneration: UInt64 = 0
    private var latestQueryGeneration: UInt64 = 0

    private static func isBetter(_ lhs: RankedCandidate, than rhs: RankedCandidate) -> Bool {
        lhs.score > rhs.score ||
            (lhs.score == rhs.score && lhs.indexedItem.sourceIndex < rhs.indexedItem.sourceIndex)
    }

    private func emptyQueryResponse(_ request: ActionSearchRequest) -> ActionSearchResponse {
        var ordered: [IndexedItem] = []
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

    private func appendItems(source: ActionSource, to ordered: inout [IndexedItem]) {
        for item in indexedItems where item.item.source == source && ordered.count < resultLimit {
            ordered.append(item)
        }
    }

    private func rankedCandidate(for item: IndexedItem, query: [Character]) -> RankedCandidate? {
        let titleScore = fuzzyScore(query: query, target: item.title, collectIndices: false).map(\.score)
        let descriptionScore = item.description.isEmpty
            ? nil
            : fuzzyScore(query: query, target: item.description, collectIndices: false)?.score
        let breadcrumbScore = item.breadcrumb.isEmpty
            ? nil
            : fuzzyScore(query: query, target: item.breadcrumb, collectIndices: false)?.score

        var bestScore = 0
        var field: MatchedField?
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
        return RankedCandidate(indexedItem: item, score: bestScore, field: field)
    }

    private func materialize(_ candidate: RankedCandidate, query: [Character]) -> FuzzyMatch {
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
