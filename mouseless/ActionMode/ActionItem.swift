import ApplicationServices
import Foundation

// MARK: - Action Source

/// Where the action was discovered
enum ActionSource: Equatable {
    case hint       // Visible UI element (from accessibility scanner)
    case menu       // Menu bar item
}

// MARK: - Action Item

/// Represents an executable action discovered via accessibility
struct ActionItem: Identifiable {
    let id = UUID()
    let element: AXUIElement
    let title: String
    let description: String?
    let breadcrumb: [String]    // Menu path: ["File", "New", "Document"]
    let source: ActionSource
    let frame: CGRect?          // nil for menu items (not visible on screen)
    let shortcut: String?       // Keyboard shortcut like "⌘N" for menu items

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

// MARK: - Fuzzy Match Result

/// Result of fuzzy matching an ActionItem
struct FuzzyMatch: Identifiable {
    var id: UUID { item.id }
    let item: ActionItem
    let score: Int
    let matchedIndices: [Int]            // Indices in title for highlighting
    let matchedDescriptionIndices: [Int] // Indices in description for highlighting
}
