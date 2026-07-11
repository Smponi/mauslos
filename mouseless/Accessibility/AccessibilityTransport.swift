import CoreGraphics
import Foundation

/// Internal seam around synchronous AX IPC. Implementations and their live node handles
/// are owned by `AccessibilityScanner` and never cross its actor isolation.
nonisolated protocol AccessibilityTransport {
    associatedtype Node: Hashable

    func application(pid: pid_t) -> Node
    func enableBrowserAccessibility(for application: Node)
    func windows(of application: Node) -> [Node]
    func snapshot(of node: Node) -> AXNodeSnapshot<Node>?
    func menuBar(of application: Node) -> Node?
    func element(at point: CGPoint, in application: Node) -> Node?
    func parent(of node: Node) -> Node?
    func perform(_ operation: TargetOperation, on node: Node) -> Bool
}

nonisolated struct AXNodeSnapshot<Node: Hashable> {
    let role: String
    let subrole: String
    let frame: CGRect?
    let isHidden: Bool
    let children: [Node]
    let visibleChildren: [Node]?
    let actions: Set<String>
    let label: String?
    let accessibilityIdentifier: String?
    let isTextElement: Bool

    init(
        role: String,
        subrole: String = "",
        frame: CGRect? = nil,
        isHidden: Bool = false,
        children: [Node] = [],
        visibleChildren: [Node]? = nil,
        actions: Set<String> = [],
        label: String? = nil,
        accessibilityIdentifier: String? = nil,
        isTextElement: Bool = false
    ) {
        self.role = role
        self.subrole = subrole
        self.frame = frame
        self.isHidden = isHidden
        self.children = children
        self.visibleChildren = visibleChildren
        self.actions = actions
        self.label = label
        self.accessibilityIdentifier = accessibilityIdentifier
        self.isTextElement = isTextElement
    }
}

nonisolated protocol AccessibilityScanClock {
    func now() -> ContinuousClock.Instant
}

nonisolated struct ContinuousScanClock: AccessibilityScanClock, Sendable {
    func now() -> ContinuousClock.Instant {
        ContinuousClock().now
    }
}

