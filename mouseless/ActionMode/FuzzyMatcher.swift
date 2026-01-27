import Foundation

// MARK: - Fuzzy Matcher

/// fzf-style fuzzy matching with scoring for ActionItems
final class FuzzyMatcher {
    // MARK: - Internal

    func setItems(_ items: [ActionItem]) {
        cachedItems = items.map { item in
            CachedItem(
                item: item,
                titleLower: Array(item.title.lowercased()),
                descLower: item.description.map { Array($0.lowercased()) },
                breadcrumbLower: item.breadcrumb.isEmpty ? nil : Array(item.breadcrumbText.lowercased())
            )
        }
    }

    /// Match query against all items, returning scored results
    /// - Parameter query: Search string (empty = return all)
    /// - Returns: Sorted matches (highest score first), capped at 100
    func match(query: String) -> [FuzzyMatch] {
        guard !query.isEmpty else {
            // No query = show all, menus first
            return Array(cachedItems
                .map { FuzzyMatch(item: $0.item, score: 0, matchedIndices: [], matchedDescriptionIndices: []) }
                .sorted { $0.item.source == .menu && $1.item.source != .menu }
                .prefix(100))
        }

        let queryChars = Array(query.lowercased())

        return Array(cachedItems
            .compactMap { cached -> FuzzyMatch? in
                // Try matching title (hint code for hints, menu title for menus)
                let titleMatch = fuzzyScore(query: queryChars, target: cached.titleLower)

                // Try matching description (element label for hints)
                let descMatch: (Int, [Int])? = {
                    guard let descLower = cached.descLower, !descLower.isEmpty else {
                        return nil
                    }
                    return fuzzyScore(query: queryChars, target: descLower)
                }()

                // Try matching breadcrumb
                let breadcrumbMatch: (Int, [Int])? = {
                    guard let bcLower = cached.breadcrumbLower else {
                        return nil
                    }
                    return fuzzyScore(query: queryChars, target: bcLower)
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
                    item: cached.item,
                    score: bestScore,
                    matchedIndices: titleIndices,
                    matchedDescriptionIndices: descIndices
                )
            }
            .sorted { $0.score > $1.score }
            .prefix(100)) // Array() wraps prefix result
    }

    // MARK: - Private

    private struct CachedItem {
        let item: ActionItem
        let titleLower: [Character]
        let descLower: [Character]?
        let breadcrumbLower: [Character]?
    }

    private var cachedItems: [CachedItem] = []

    // MARK: - Scoring Algorithm

    /// Calculate fuzzy match score and matched indices using O(1) array indexing
    /// - Returns: (score, matchedIndices) or nil if no match
    private func fuzzyScore(query: [Character], target: [Character]) -> (Int, [Int])? {
        var score = 0
        var matchedIndices: [Int] = []
        var qi = 0
        var prevMatchIndex: Int?

        for ti in 0..<target.count {
            guard qi < query.count else {
                break
            }

            if query[qi] == target[ti] {
                matchedIndices.append(ti)

                // Bonus: consecutive match
                if let prev = prevMatchIndex, ti == prev + 1 {
                    score += 15
                }

                // Bonus: word boundary (after space, dash, underscore)
                if ti == 0 {
                    score += 20 // Start of string
                } else {
                    let prevChar = target[ti - 1]
                    if prevChar == " " || prevChar == "-" || prevChar == "_" {
                        score += 10
                    }
                }

                score += 5 // Base match score
                prevMatchIndex = ti
                qi += 1
            }
        }

        // All query chars must match
        guard qi == query.count else {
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
