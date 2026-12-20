import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - SystemAXNode

/// Retained AX handle confined to `AccessibilityScanner`'s actor. Deliberately not Sendable.
nonisolated final class SystemAXNode: Hashable {
    // MARK: - Lifecycle

    init(_ element: AXUIElement) {
        storage = Unmanaged.passRetained(element)
        // Per-handle timeout: child objects do not inherit their application's timeout.
        AXUIElementSetMessagingTimeout(element, 0.1)
        // Local read of the element's token, no IPC. 0 (system-wide element) never matches a process.
        var pid: pid_t = 0
        let status = AXUIElementGetPid(element, &pid)
        self.pid = status == .success ? pid : 0
    }

    deinit {
        storage.release()
    }

    // MARK: - Internal

    /// Owning process; decides the thread an AX call on this handle runs on (`OwnProcessAXRouting`).
    let pid: pid_t

    var element: AXUIElement {
        storage.takeUnretainedValue()
    }

    static func == (lhs: SystemAXNode, rhs: SystemAXNode) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }

    // MARK: - Private

    private let storage: Unmanaged<AXUIElement>
}

// MARK: - SystemAccessibilityTransport

nonisolated struct SystemAccessibilityTransport: AccessibilityTransport {
    // MARK: - Lifecycle

    init(routing: OwnProcessAXRouting = OwnProcessAXRouting()) {
        self.routing = routing
    }

    // MARK: - Internal

    /// Every call that reaches an element goes through `routing`: own-process calls run on main.
    let routing: OwnProcessAXRouting

    func application(pid: pid_t) -> SystemAXNode {
        SystemAXNode(AXUIElementCreateApplication(pid))
    }

    func systemWide() -> SystemAXNode {
        SystemAXNode(AXUIElementCreateSystemWide())
    }

    func focusedElement(of systemWide: SystemAXNode) -> SystemAXNode? {
        node(attribute: kAXFocusedUIElementAttribute as CFString, of: systemWide)
    }

    @discardableResult
    func enableBrowserAccessibility(for application: SystemAXNode) -> Int {
        routing.run(for: application.pid) {
            AXUIElementSetAttributeValue(
                application.element,
                "AXManualAccessibility" as CFString,
                true as CFTypeRef
            )
            AXUIElementSetAttributeValue(
                application.element,
                "AXEnhancedUserInterface" as CFString,
                true as CFTypeRef
            )
        }
        return 2
    }

    func windows(of application: SystemAXNode) -> [SystemAXNode] {
        nodeArray(attribute: kAXWindowsAttribute as CFString, of: application)
    }

    func focusedWindow(of application: SystemAXNode) -> SystemAXNode? {
        node(attribute: kAXFocusedWindowAttribute as CFString, of: application)
    }

    func snapshot(of node: SystemAXNode, using plan: AXAttributePlan) -> AXNodeSnapshot<SystemAXNode>? {
        var rawValues: CFArray?
        let error = routing.run(for: node.pid) {
            AXUIElementCopyMultipleAttributeValues(
                node.element,
                plan.attributeNames as CFArray,
                AXCopyMultipleAttributeOptions(rawValue: 0),
                &rawValues
            )
        }
        guard error == .success, let rawValues = rawValues as? [Any],
              rawValues.count == plan.requestedAttributeCount
        else {
            return nil
        }

        return decodeSnapshot(Dictionary(uniqueKeysWithValues: zip(plan.attributes, rawValues)))
    }

    /// Decode one batch on the scanner executor; also testable without contacting another process.
    func decodeSnapshot(_ values: [AXAttributePlan.Attribute: Any]) -> AXNodeSnapshot<SystemAXNode> {
        let visibleChildren = value(.visibleChildren, in: values) as? [AXUIElement]
        let children = value(.children, in: values) as? [AXUIElement] ?? []
        let role = string(value(.role, in: values)) ?? ""
        let description = string(value(.description, in: values))
        let title = string(value(.title, in: values))
        let textValue = string(value(.value, in: values))
        let label = firstNonempty(description, title, textValue)
        return AXNodeSnapshot(
            role: role,
            subrole: string(value(.subrole, in: values)) ?? "",
            frame: frame(
                frame: value(.frame, in: values),
                position: value(.position, in: values),
                size: value(.size, in: values)
            ),
            isHidden: bool(value(.hidden, in: values), fallback: false),
            children: visibleChildren == nil ? children.map(SystemAXNode.init) : [],
            visibleChildren: visibleChildren.map { $0.map(SystemAXNode.init) },
            totalChildCount: children.count,
            label: label,
            accessibilityIdentifier: string(value(.identifier, in: values)),
            isTextElement: textRoles.contains(role) || (label?.count ?? 0) >= 2,
            isEnabled: bool(value(.enabled, in: values), fallback: true),
            isFocusable: bool(value(.focusable, in: values), fallback: false),
            domClasses: value(.domClassList, in: values) as? [String] ?? [],
            hasVerticalScrollBar: nodeValue(value(.verticalScrollBar, in: values)) != nil,
            hasHorizontalScrollBar: nodeValue(value(.horizontalScrollBar, in: values)) != nil,
            shortcut: shortcut(
                character: string(value(.menuItemCommandCharacter, in: values)),
                modifiers: int(value(.menuItemCommandModifiers, in: values))
            )
        )
    }

    func actions(of node: SystemAXNode) -> Set<String> {
        var rawActions: CFArray?
        guard routing.run(for: node.pid, { AXUIElementCopyActionNames(node.element, &rawActions) }) == .success,
              let actions = rawActions as? [String]
        else {
            return []
        }
        return Set(actions)
    }

    func menuBar(of application: SystemAXNode) -> SystemAXNode? {
        node(attribute: kAXMenuBarAttribute as CFString, of: application)
    }

    func element(at point: CGPoint, in application: SystemAXNode) -> SystemAXNode? {
        var rawElement: AXUIElement?
        let error = routing.run(for: application.pid) {
            AXUIElementCopyElementAtPosition(application.element, Float(point.x), Float(point.y), &rawElement)
        }
        guard error == .success, let rawElement
        else {
            return nil
        }
        return SystemAXNode(rawElement)
    }

    func parent(of node: SystemAXNode) -> SystemAXNode? {
        self.node(attribute: kAXParentAttribute as CFString, of: node)
    }

    func perform(_ operation: TargetOperation, on node: SystemAXNode) -> Bool {
        if operation == .validate {
            return true
        }
        let action: CFString =
            switch operation {
            case .press:
                kAXPressAction as CFString
            case .showMenu:
                kAXShowMenuAction as CFString
            case .validate:
                kAXPressAction as CFString
            }
        return routing.run(for: node.pid) { AXUIElementPerformAction(node.element, action) } == .success
    }

    // MARK: - Private

    private let textRoles: Set = [
        "AXStaticText", "AXLink", "AXButton", "AXMenuItem", "AXOutlineRow",
        "AXTreeItem", "AXListItem", "AXCell",
    ]

    private func value(
        _ attribute: AXAttributePlan.Attribute,
        in values: [AXAttributePlan.Attribute: Any]
    )
        -> Any {
        values[attribute] ?? NSNull()
    }

    private func copyValue(_ attribute: CFString, of node: SystemAXNode, into rawValue: inout CFTypeRef?) -> AXError {
        routing.run(for: node.pid) { AXUIElementCopyAttributeValue(node.element, attribute, &rawValue) }
    }

    private func node(attribute: CFString, of node: SystemAXNode) -> SystemAXNode? {
        var rawValue: CFTypeRef?
        guard copyValue(attribute, of: node, into: &rawValue) == .success,
              let rawValue,
              CFGetTypeID(rawValue) == AXUIElementGetTypeID()
        else {
            return nil
        }
        let element = unsafeBitCast(rawValue, to: AXUIElement.self)
        return SystemAXNode(element)
    }

    private func nodeArray(attribute: CFString, of node: SystemAXNode) -> [SystemAXNode] {
        var rawValue: CFTypeRef?
        guard copyValue(attribute, of: node, into: &rawValue) == .success,
              let elements = rawValue as? [AXUIElement]
        else {
            return []
        }
        return elements.map(SystemAXNode.init)
    }

    private func nodeValue(_ value: Any) -> SystemAXNode? {
        let object = value as AnyObject
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else {
            return nil
        }
        return SystemAXNode(unsafeBitCast(object, to: AXUIElement.self))
    }

    private func frame(frame: Any, position: Any, size sizeValue: Any) -> CGRect? {
        if let rect = rect(frame) {
            return rect
        }
        guard let point = point(position), let size = size(sizeValue) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private func rect(_ value: Any) -> CGRect? {
        let object = value as AnyObject
        guard CFGetTypeID(object) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeBitCast(object, to: AXValue.self)
        var rect = CGRect.zero
        return AXValueGetValue(axValue, .cgRect, &rect) ? rect : nil
    }

    private func point(_ value: Any) -> CGPoint? {
        let object = value as AnyObject
        guard CFGetTypeID(object) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeBitCast(object, to: AXValue.self)
        var point = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &point) ? point : nil
    }

    private func size(_ value: Any) -> CGSize? {
        let object = value as AnyObject
        guard CFGetTypeID(object) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeBitCast(object, to: AXValue.self)
        var size = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &size) ? size : nil
    }

    private func string(_ value: Any) -> String? {
        guard let string = value as? String, !string.isEmpty else {
            return nil
        }
        return string
    }

    private func bool(_ value: Any, fallback: Bool) -> Bool {
        value as? Bool ?? fallback
    }

    private func int(_ value: Any) -> Int? {
        value as? Int
    }

    private func firstNonempty(_ values: String?...) -> String? {
        values.compactMap { $0 }.first
    }

    private func shortcut(character: String?, modifiers: Int?) -> String? {
        guard let character else {
            return nil
        }
        let modifiers = modifiers ?? 0
        var result = ""
        if modifiers & 0x4 != 0 {
            result += "⌃"
        }
        if modifiers & 0x2 != 0 {
            result += "⌥"
        }
        if modifiers & 0x1 != 0 {
            result += "⇧"
        }
        return result + "⌘" + character.uppercased()
    }
}
