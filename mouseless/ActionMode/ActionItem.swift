import ApplicationServices
import Foundation

// MARK: - ActionSource

/// Where the action was discovered
nonisolated enum ActionSource: Hashable {
    case hint // Visible UI element (from accessibility scanner)
    case menu // Menu bar item
}

// MARK: - ActionItem

/// Represents an executable action discovered via accessibility
nonisolated struct ActionItem: Identifiable {
    let id = UUID()

    /// Wrapper für den AXUIElement mit korrektem Memory Management.
    /// Siehe AXElementRef.swift für Details.
    ///
    /// ActionItem wird oft kopiert (z.B. in Arrays, beim Filtern).
    /// Ohne den Wrapper würde der AXUIElement-Pointer kopiert werden,
    /// aber nicht der Reference Count → Double-Free Crash.
    let elementRef: AXElementRef

    let title: String
    let description: String?
    let breadcrumb: [String] // Menu path: ["File", "New", "Document"]
    let source: ActionSource
    let frame: CGRect? // nil for menu items (not visible on screen)
    let shortcut: String? // Keyboard shortcut like "⌘N" for menu items

    // Enhanced fields for text highlighting
    let displayText: String? // Searchable/displayable text
    let isTextElement: Bool // true = text content, false = icon/image

    /// Convenience accessor für den rohen AXUIElement.
    var element: AXUIElement {
        elementRef.element
    }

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
nonisolated struct FuzzyMatch: Identifiable {
    let item: ActionItem
    let score: Int
    let matchedIndices: [Int] // Indices in title for highlighting
    let matchedDescriptionIndices: [Int] // Indices in description for highlighting

    var id: UUID {
        item.id
    }
}
