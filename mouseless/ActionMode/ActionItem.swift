import CoreGraphics
import Foundation

// MARK: - ActionSource

nonisolated enum ActionSource: Hashable, Sendable {
    case hint
    case menu
}

// MARK: - ActionItem

/// Search/UI projection retaining only the stable value identity needed for
/// just-in-time target resolution immediately before execution.
nonisolated struct ActionItem: Identifiable, Equatable, Sendable {
    let target: TargetSnapshot
    let title: String
    let description: String?
    let breadcrumb: [String]
    let source: ActionSource
    let frame: CGRect?
    let shortcut: String?
    let displayText: String?
    let isTextElement: Bool

    var id: UUID {
        target.id
    }

    var breadcrumbText: String {
        breadcrumb.joined(separator: " › ")
    }
}

// MARK: - FuzzyMatch

nonisolated struct FuzzyMatch: Identifiable, Sendable {
    let item: ActionItem
    let score: Int
    let matchedIndices: [Int]
    let matchedDescriptionIndices: [Int]

    var id: UUID {
        item.id
    }
}
