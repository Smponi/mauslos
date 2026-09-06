import CoreGraphics
import Foundation

// MARK: - AccessibilityTransport

/// Internal seam around synchronous AX IPC. Implementations and their live node handles
/// are owned by `AccessibilityScanner` and never cross its actor isolation.
nonisolated protocol AccessibilityTransport: Sendable {
    associatedtype Node: Hashable

    func application(pid: pid_t) -> Node
    func systemWide() -> Node
    func focusedElement(of systemWide: Node) -> Node?
    @discardableResult
    func enableBrowserAccessibility(for application: Node) -> Int
    func windows(of application: Node) -> [Node]
    func focusedWindow(of application: Node) -> Node?
    func snapshot(of node: Node, using plan: AXAttributePlan) -> AXNodeSnapshot<Node>?
    func actions(of node: Node) -> Set<String>
    func menuBar(of application: Node) -> Node?
    func element(at point: CGPoint, in application: Node) -> Node?
    func parent(of node: Node) -> Node?
    func perform(_ operation: TargetOperation, on node: Node) -> Bool
}

// MARK: - AXNodeSnapshot

nonisolated struct AXNodeSnapshot<Node: Hashable> {
    // MARK: - Lifecycle

    init(
        role: String,
        subrole: String = "",
        frame: CGRect? = nil,
        isHidden: Bool = false,
        children: [Node] = [],
        // nil means unavailable; an empty array authoritatively ends visible traversal.
        // swiftlint:disable:next discouraged_optional_collection
        visibleChildren: [Node]? = nil,
        totalChildCount: Int? = nil,
        actions: Set<String> = [],
        label: String? = nil,
        accessibilityIdentifier: String? = nil,
        isTextElement: Bool = false,
        isEnabled: Bool = true,
        isFocusable: Bool = false,
        domClasses: [String] = [],
        hasVerticalScrollBar: Bool = false,
        hasHorizontalScrollBar: Bool = false,
        shortcut: String? = nil
    ) {
        self.role = role
        self.subrole = subrole
        self.frame = frame
        self.isHidden = isHidden
        self.children = children
        self.visibleChildren = visibleChildren
        self.totalChildCount = totalChildCount ?? children.count
        self.actions = actions
        self.label = label
        self.accessibilityIdentifier = accessibilityIdentifier
        self.isTextElement = isTextElement
        self.isEnabled = isEnabled
        self.isFocusable = isFocusable
        self.domClasses = domClasses
        self.hasVerticalScrollBar = hasVerticalScrollBar
        self.hasHorizontalScrollBar = hasHorizontalScrollBar
        self.shortcut = shortcut
    }

    // MARK: - Internal

    let role: String
    let subrole: String
    let frame: CGRect?
    let isHidden: Bool
    let children: [Node]
    // swiftlint:disable:next discouraged_optional_collection
    let visibleChildren: [Node]?
    /// Full AXChildren count for scroll heuristics, independent of retained traversal handles.
    let totalChildCount: Int
    var actions: Set<String>
    let label: String?
    let accessibilityIdentifier: String?
    let isTextElement: Bool
    let isEnabled: Bool
    let isFocusable: Bool
    let domClasses: [String]
    let hasVerticalScrollBar: Bool
    let hasHorizontalScrollBar: Bool
    let shortcut: String?
}

// MARK: Sendable

extension AXNodeSnapshot: Sendable where Node: Sendable {}

// MARK: - AccessibilityScanClock

nonisolated protocol AccessibilityScanClock: Sendable {
    func now() -> ContinuousClock.Instant
}

// MARK: - ContinuousScanClock

nonisolated struct ContinuousScanClock: AccessibilityScanClock {
    func now() -> ContinuousClock.Instant {
        ContinuousClock().now
    }
}
