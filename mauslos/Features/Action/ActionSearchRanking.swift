import Foundation

// MARK: - ActionSearchMatchedField

nonisolated enum ActionSearchMatchedField {
    case title
    case description
    case breadcrumb
}

// MARK: - ActionSearchIndexedItem

nonisolated struct ActionSearchIndexedItem {
    let item: ActionItem
    let sourceIndex: Int
    let title: [Character]
    let description: [Character]
    let breadcrumb: [Character]
}

// MARK: - ActionSearchRankedCandidate

nonisolated struct ActionSearchRankedCandidate {
    let indexedItem: ActionSearchIndexedItem
    let score: Int
    let field: ActionSearchMatchedField
}

// MARK: - ActionSearchTopMatches

/// Worst-first bounded heap. Final output is best-first with source order as the stable tie-break.
nonisolated struct ActionSearchTopMatches {
    // MARK: - Lifecycle

    init(limit: Int) {
        self.limit = limit
    }

    // MARK: - Internal

    private(set) var comparisonCount = 0

    var count: Int {
        heap.count
    }

    mutating func insert(_ candidate: ActionSearchRankedCandidate) {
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

    mutating func sorted() -> [ActionSearchRankedCandidate] {
        heap.sorted { lhs, rhs in
            comparisonCount += 1
            return Self.isBetter(lhs, than: rhs)
        }
    }

    // MARK: - Private

    private let limit: Int
    private var heap: [ActionSearchRankedCandidate] = []

    private static func isBetter(_ lhs: ActionSearchRankedCandidate, than rhs: ActionSearchRankedCandidate) -> Bool {
        lhs.score > rhs.score ||
            (lhs.score == rhs.score && lhs.indexedItem.sourceIndex < rhs.indexedItem.sourceIndex)
    }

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

    private mutating func isBetter(
        _ lhs: ActionSearchRankedCandidate,
        than rhs: ActionSearchRankedCandidate
    )
        -> Bool {
        comparisonCount += 1
        return Self.isBetter(lhs, than: rhs)
    }

    private mutating func isWorse(
        _ lhs: ActionSearchRankedCandidate,
        than rhs: ActionSearchRankedCandidate
    )
        -> Bool {
        comparisonCount += 1
        return Self.isBetter(rhs, than: lhs)
    }
}
