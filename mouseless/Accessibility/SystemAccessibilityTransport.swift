import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - SystemAXNode

/// Retained AX handle confined to `AccessibilityScanner`'s actor. Deliberately not Sendable.
nonisolated final class SystemAXNode: Hashable {
    // MARK: - Lifecycle

    init(_ element: AXUIElement) {
        storage = Unmanaged.passRetained(element)
    }

    deinit {
        storage.release()
    }

    // MARK: - Internal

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
    // MARK: - Internal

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
        return 2
    }

    func windows(of application: SystemAXNode) -> [SystemAXNode] {
        nodeArray(attribute: kAXWindowsAttribute as CFString, of: application)
    }

    func snapshot(of node: SystemAXNode) -> AXNodeSnapshot<SystemAXNode>? {
        var rawValues: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(
            node.element,
            attributeNames as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0),
            &rawValues
        )
        guard error == .success, let values = rawValues as? [Any], values.count == attributeNames.count else {
            return nil
        }

        let role = string(values[0]) ?? ""
        let description = string(values[8])
        let title = string(values[9])
        let value = string(values[10])
        let label = firstNonempty(description, title, value)
        return AXNodeSnapshot(
            role: role,
            subrole: string(values[1]) ?? "",
            frame: frame(frame: values[2], position: values[3], size: values[4]),
            isHidden: bool(values[5], fallback: false),
            children: nodes(values[6]),
            visibleChildren: nodes(values[7]),
            label: label,
            accessibilityIdentifier: string(values[11]),
            isTextElement: textRoles.contains(role) || (label?.count ?? 0) >= 2,
            isEnabled: bool(values[12], fallback: true),
            isFocusable: bool(values[13], fallback: false),
            domClasses: values[14] as? [String] ?? [],
            hasVerticalScrollBar: nodeValue(values[15]) != nil,
            hasHorizontalScrollBar: nodeValue(values[16]) != nil,
            shortcut: shortcut(character: string(values[17]), modifiers: int(values[18]))
        )
    }

    func actions(of node: SystemAXNode) -> Set<String> {
        var rawActions: CFArray?
        guard AXUIElementCopyActionNames(node.element, &rawActions) == .success,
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
        guard AXUIElementCopyElementAtPosition(
            application.element,
            Float(point.x),
            Float(point.y),
            &rawElement
        ) == .success, let rawElement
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
        return AXUIElementPerformAction(node.element, action) == .success
    }

    // MARK: - Private

    private let attributeNames = [
        "AXRole",
        "AXSubrole",
        "AXFrame",
        "AXPosition",
        "AXSize",
        "AXHidden",
        "AXChildren",
        "AXVisibleChildren",
        "AXDescription",
        "AXTitle",
        "AXValue",
        "AXIdentifier",
        "AXEnabled",
        "AXFocusable",
        "AXDOMClassList",
        "AXVerticalScrollBar",
        "AXHorizontalScrollBar",
        "AXMenuItemCmdChar",
        "AXMenuItemCmdModifiers",
    ]

    private let textRoles: Set = [
        "AXStaticText", "AXLink", "AXButton", "AXMenuItem", "AXOutlineRow",
        "AXTreeItem", "AXListItem", "AXCell",
    ]

    private func node(attribute: CFString, of node: SystemAXNode) -> SystemAXNode? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node.element, attribute, &rawValue) == .success,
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
        guard AXUIElementCopyAttributeValue(node.element, attribute, &rawValue) == .success,
              let elements = rawValue as? [AXUIElement]
        else {
            return []
        }
        return elements.map(SystemAXNode.init)
    }

    private func nodes(_ value: Any) -> [SystemAXNode] {
        guard let elements = value as? [AXUIElement] else {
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
