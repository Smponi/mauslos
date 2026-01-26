import ApplicationServices
import Foundation

// MARK: - ActionSource

/// Where the action was discovered
enum ActionSource: Equatable {
    case hint // Visible UI element (from accessibility scanner)
    case menu // Menu bar item
}

// MARK: - ActionItem

/// Represents an executable action discovered via accessibility
struct ActionItem: Identifiable {
    let id = UUID()
    let element: AXUIElement
    let title: String
    let description: String?
    let breadcrumb: [String] // Menu path: ["File", "New", "Document"]
    let source: ActionSource
    let frame: CGRect? // nil for menu items (not visible on screen)
    let shortcut: String? // Keyboard shortcut like "⌘N" for menu items

    // Enhanced fields for text highlighting
    let displayText: String?  // Searchable/displayable text
    let isTextElement: Bool   // true = text content, false = icon/image

    var breadcrumbText: String {
        breadcrumb.joined(separator: " › ")
    }

    /// Execute the action by pressing the element
    @discardableResult
    func execute() -> Bool {
        element.press()
    }

    /// Show context menu (right-click) for the element
    @discardableResult
    func showContextMenu() -> Bool {
        element.showMenu()
    }
}

// MARK: - FuzzyMatch

/// Result of fuzzy matching an ActionItem
struct FuzzyMatch: Identifiable {
    let item: ActionItem
    let score: Int
    let matchedIndices: [Int] // Indices in title for highlighting
    let matchedDescriptionIndices: [Int] // Indices in description for highlighting

    var id: UUID { item.id }
}
