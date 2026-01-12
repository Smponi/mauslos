import Foundation

// MARK: - Fuzzy Matcher

/// fzf-style fuzzy matching with scoring for ActionItems
final class FuzzyMatcher {
    // MARK: - Internal

    func setItems(_ items: [ActionItem]) {
        allItems = items
    }

    /// Match query against all items, returning scored results
    /// - Parameter query: Search string (empty = return all)
    /// - Returns: Sorted matches (highest score first), capped at 100
    func match(query: String) -> [FuzzyMatch] {
        guard !query.isEmpty else {
            // No query = show all, menus first
            return Array(allItems
                .map { FuzzyMatch(item: $0, score: 0, matchedIndices: [], matchedDescriptionIndices: []) }
                .sorted { $0.item.source == .menu && $1.item.source != .menu }
                .prefix(100))
        }

        let queryLower = query.lowercased()

        return Array(allItems
            .compactMap { item -> FuzzyMatch? in
                // Try matching title (hint code for hints, menu title for menus)
                let titleMatch = fuzzyScore(query: queryLower, target: item.title.lowercased())

                // Try matching description (element label for hints)
                let descMatch: (Int, [Int])? = {
                    guard let desc = item.description, !desc.isEmpty else {
                        return nil
                    }
                    return fuzzyScore(query: queryLower, target: desc.lowercased())
                }()

                // Try matching breadcrumb
                let breadcrumbMatch: (Int, [Int])? = {
                    guard !item.breadcrumb.isEmpty else {
                        return nil
                    }
                    return fuzzyScore(query: queryLower, target: item.breadcrumbText.lowercased())
                }()

                // Pick best match
                var bestScore = 0
                var titleIndices: [Int] = []
                var descIndices: [Int] = []

                if let (score, indices) = titleMatch {
                    bestScore = score
                    titleIndices = indices
                }

                if let (score, indices) = descMatch, score > bestScore {
                    bestScore = score
                    titleIndices = [] // Clear title match
                    descIndices = indices
                }

                if let (score, _) = breadcrumbMatch, score / 2 > bestScore {
                    bestScore = score / 2
                    titleIndices = []
                    descIndices = []
                }

                guard bestScore > 0 || titleMatch != nil || descMatch != nil else {
                    return nil
                }

                return FuzzyMatch(
                    item: item,
                    score: bestScore,
                    matchedIndices: titleIndices,
                    matchedDescriptionIndices: descIndices
                )
            }
            .sorted { $0.score > $1.score }
            .prefix(100)) // Array() wraps prefix result
    }

    // MARK: - Private

    private var allItems: [ActionItem] = []

    // MARK: - Scoring Algorithm

    /// Calculate fuzzy match score and matched indices
    /// - Returns: (score, matchedIndices) or nil if no match
    private func fuzzyScore(query: String, target: String) -> (Int, [Int])? {
        var score = 0
        var matchedIndices: [Int] = []
        var targetIndex = target.startIndex
        var queryIndex = query.startIndex
        var prevMatchIndex: Int?

        while queryIndex < query.endIndex && targetIndex < target.endIndex {
            let queryChar = query[queryIndex]
            let targetChar = target[targetIndex]
            let currentIndex = target.distance(from: target.startIndex, to: targetIndex)

            if queryChar == targetChar {
                matchedIndices.append(currentIndex)

                // Bonus: consecutive match
                if let prev = prevMatchIndex, currentIndex == prev + 1 {
                    score += 15
                }

                // Bonus: word boundary (after space, dash, underscore)
                if currentIndex == 0 {
                    score += 20 // Start of string
                } else {
                    let prevIdx = target.index(before: targetIndex)
                    let prevChar = target[prevIdx]
                    if prevChar == " " || prevChar == "-" || prevChar == "_" {
                        score += 10
                    }
                }

                score += 5 // Base match score
                prevMatchIndex = currentIndex
                queryIndex = query.index(after: queryIndex)
            }

            targetIndex = target.index(after: targetIndex)
        }

        // All query chars must match
        guard queryIndex == query.endIndex else {
            return nil
        }

        // Penalty: gaps between matches
        if matchedIndices.count > 1,
           let first = matchedIndices.first,
           let last = matchedIndices.last {
            let totalGap = last - first - (matchedIndices.count - 1)
            score -= totalGap
        }

        // Bonus: shorter target (prefer exact matches)
        score += max(0, 30 - target.count)

        return (score, matchedIndices)
    }
}
