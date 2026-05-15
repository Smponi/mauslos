//
//  AccessibilityTreeDumper.swift
//  mouseless
//
//  Diagnostik-Tool zum Vergleichen von AX-Trees zwischen Apps (Firefox vs Electron)
//

import ApplicationServices
import Cocoa

private func emit(_ message: String) {
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}

// MARK: - AccessibilityTreeDumper

class AccessibilityTreeDumper {
    // MARK: - Internal

    struct DumpedElement {
        let depth: Int
        let role: String
        let subrole: String
        let title: String?
        let description: String?
        let value: String?
        let frame: CGRect?
        let actions: [String]
        let childCount: Int
        let visibleChildCount: Int
        let allAttributes: [String]
        let interestingAttributes: [String: String]
    }

    struct DumpStats {
        var totalElements = 0
        var maxDepth = 0
        var roleCount: [String: Int] = [:]
        var elementsWithActions = 0
        var elementsWithChildren = 0
        var elementsWithVisibleChildren = 0
        var emptyChildrenButVisibleChildren = 0
    }

    /// Dumpt den kompletten AX-Tree der frontmost App
    func dumpFrontmostApp(maxDepth: Int = 50) -> (elements: [DumpedElement], stats: DumpStats, appInfo: String) {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return ([], DumpStats(), "No frontmost app")
        }

        let bundleID = frontApp.bundleIdentifier ?? "unknown"
        let appName = frontApp.localizedName ?? "Unknown"
        let appInfo = "\(appName) (\(bundleID)) - PID: \(frontApp.processIdentifier)"

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

        var elements: [DumpedElement] = []
        var stats = DumpStats()

        // Versuche verschiedene Einstiegspunkte
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)

        if let windows = windowsRef as? [AXUIElement], !windows.isEmpty {
            for (idx, window) in windows.enumerated() {
                emit("[DEBUG] --- Window \(idx + 1) ---")
                dumpRecursively(element: window, depth: 0, maxDepth: maxDepth, into: &elements, stats: &stats)
            }
        } else {
            emit("[DEBUG] No AXWindows found, scanning app root directly")
            dumpRecursively(element: appElement, depth: 0, maxDepth: maxDepth, into: &elements, stats: &stats)
        }

        return (elements, stats, appInfo)
    }

    /// Gibt einen lesbaren Report aus
    func printReport(elements: [DumpedElement], stats: DumpStats, appInfo: String) {
        emit("\n" + String(repeating: "=", count: 80))
        emit("ACCESSIBILITY TREE DUMP")
        emit("App: \(appInfo)")
        emit(String(repeating: "=", count: 80))

        emit("\n--- STATISTICS ---")
        emit("Total elements: \(stats.totalElements)")
        emit("Max depth reached: \(stats.maxDepth)")
        emit("Elements with actions: \(stats.elementsWithActions)")
        emit("Elements with AXChildren: \(stats.elementsWithChildren)")
        emit("Elements with AXVisibleChildren: \(stats.elementsWithVisibleChildren)")
        emit("Empty AXChildren BUT has AXVisibleChildren: \(stats.emptyChildrenButVisibleChildren)")

        emit("\n--- ROLE DISTRIBUTION ---")
        let sortedRoles = stats.roleCount.sorted { $0.value > $1.value }
        for (role, count) in sortedRoles.prefix(30) {
            emit("  \(role): \(count)")
        }

        emit("\n--- FIRST 100 ELEMENTS (showing clickable candidates) ---")
        for (idx, el) in elements.prefix(100).enumerated() {
            let indent = String(repeating: "  ", count: el.depth)
            let frameStr = el.frame
                .map { "(\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height)))" } ?? "no-frame"
            let actionsStr = el.actions.isEmpty ? "" : " actions=[\(el.actions.joined(separator: ","))]"
            let titleStr = el.title.map { " title=\"\($0.prefix(30))\"" } ?? ""
            let childInfo = "children=\(el.childCount) visible=\(el.visibleChildCount)"

            emit(
                "\(idx): \(indent)\(el.role)\(el.subrole.isEmpty ? "" : "/\(el.subrole)") \(frameStr)\(actionsStr)\(titleStr) \(childInfo)"
            )
        }

        // Besonders interessant: Elemente ohne AXChildren aber mit AXVisibleChildren
        if stats.emptyChildrenButVisibleChildren > 0 {
            emit("\n--- CRITICAL: Elements with empty AXChildren but AXVisibleChildren present ---")
            for el in elements where el.childCount == 0 && el.visibleChildCount > 0 {
                let frameStr = el.frame
                    .map { "(\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height)))" } ?? "no-frame"
                emit("  \(el.role) \(frameStr) - visibleChildren=\(el.visibleChildCount)")
            }
        }

        emit(String(repeating: "=", count: 80))
    }

    /// Kompakter JSON-artiger Export für Vergleiche
    func exportJSON(elements _: [DumpedElement], stats: DumpStats, appInfo: String) -> String {
        var output = "{\n"
        output += "  \"app\": \"\(appInfo)\",\n"
        output += "  \"stats\": {\n"
        output += "    \"total\": \(stats.totalElements),\n"
        output += "    \"maxDepth\": \(stats.maxDepth),\n"
        output += "    \"withActions\": \(stats.elementsWithActions),\n"
        output += "    \"withChildren\": \(stats.elementsWithChildren),\n"
        output += "    \"withVisibleChildren\": \(stats.elementsWithVisibleChildren),\n"
        output += "    \"emptyChildrenButVisible\": \(stats.emptyChildrenButVisibleChildren)\n"
        output += "  },\n"
        output += "  \"roles\": {\n"
        let sortedRoles = stats.roleCount.sorted { $0.value > $1.value }
        let roleLines = sortedRoles.prefix(20).map { "    \"\($0.key)\": \($0.value)" }
        output += roleLines.joined(separator: ",\n")
        output += "\n  }\n"
        output += "}"
        return output
    }

    // MARK: - Private

    private func dumpRecursively(
        element: AXUIElement,
        depth: Int,
        maxDepth: Int,
        into elements: inout [DumpedElement],
        stats: inout DumpStats
    ) {
        guard depth < maxDepth else {
            return
        }

        stats.totalElements += 1
        stats.maxDepth = max(stats.maxDepth, depth)

        let snapshot = snapshotElement(element, depth: depth, stats: &stats)
        elements.append(snapshot.element)

        for child in snapshot.childrenToScan {
            dumpRecursively(element: child, depth: depth + 1, maxDepth: maxDepth, into: &elements, stats: &stats)
        }
    }

    private func snapshotElement(
        _ element: AXUIElement,
        depth: Int,
        stats: inout DumpStats
    )
        -> (element: DumpedElement, childrenToScan: [AXUIElement]) {
        var attrNamesRef: CFArray?
        AXUIElementCopyAttributeNames(element, &attrNamesRef)
        let allAttributes = (attrNamesRef as? [String]) ?? []

        let role = getString(element, kAXRoleAttribute) ?? ""
        let subrole = getString(element, kAXSubroleAttribute) ?? ""
        let title = getString(element, kAXTitleAttribute)
        let description = getString(element, kAXDescriptionAttribute)
        let value = getString(element, kAXValueAttribute)
        let frame = getFrame(of: element)

        var actionsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, "AXActions" as CFString, &actionsRef)
        let actions = (actionsRef as? [String]) ?? []
        if !actions.isEmpty {
            stats.elementsWithActions += 1
        }

        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
        let children = (childrenRef as? [AXUIElement]) ?? []

        var visibleChildrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, "AXVisibleChildren" as CFString, &visibleChildrenRef)
        let visibleChildren = (visibleChildrenRef as? [AXUIElement]) ?? []
        recordChildStats(children: children, visibleChildren: visibleChildren, stats: &stats)

        let childCount = children.count
        let visibleChildCount = visibleChildren.count
        stats.roleCount[role, default: 0] += 1

        let dumped = DumpedElement(
            depth: depth,
            role: role,
            subrole: subrole,
            title: title,
            description: description,
            value: value,
            frame: frame,
            actions: actions,
            childCount: childCount,
            visibleChildCount: visibleChildCount,
            allAttributes: allAttributes,
            interestingAttributes: interestingAttributes(for: element)
        )

        var childrenToScan = children
        if childrenToScan.isEmpty && !visibleChildren.isEmpty {
            childrenToScan = visibleChildren
        }
        return (dumped, childrenToScan)
    }

    private func recordChildStats(
        children: [AXUIElement],
        visibleChildren: [AXUIElement],
        stats: inout DumpStats
    ) {
        if !children.isEmpty {
            stats.elementsWithChildren += 1
        }
        if !visibleChildren.isEmpty {
            stats.elementsWithVisibleChildren += 1
        }
        if children.isEmpty && !visibleChildren.isEmpty {
            stats.emptyChildrenButVisibleChildren += 1
        }
    }

    private func interestingAttributes(for element: AXUIElement) -> [String: String] {
        let interestingKeys = [
            "AXEnabled",
            "AXFocused",
            "AXSelected",
            "AXIdentifier",
            "AXDOMIdentifier",
            "AXDOMClassList",
        ]
        return interestingKeys.reduce(into: [:]) { attributes, key in
            if let val = getString(element, key) {
                attributes[key] = val
            }
        }
    }

    private func getString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        if let str = value as? String {
            return str
        }
        if let bool = value as? Bool {
            return bool ? "true" : "false"
        }
        if let num = value as? NSNumber {
            return num.stringValue
        }
        return nil
    }

    private func getFrame(of element: AXUIElement) -> CGRect? {
        var posVal: CGPoint = .zero
        var sizeVal: CGSize = .zero

        // Try AXFrame first
        var frameRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXFrame" as CFString, &frameRef) == .success,
           let frameRef, CFGetTypeID(frameRef) == AXValueGetTypeID() {
            var rect: CGRect = .zero
            // swiftlint:disable:next force_cast
            if AXValueGetValue(frameRef as! AXValue, .cgRect, &rect) {
                return rect
            }
        }

        // Fallback
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)

        guard let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        AXValueGetValue(posRef as! AXValue, .cgPoint, &posVal)

        guard let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &sizeVal)

        return CGRect(origin: posVal, size: sizeVal)
    }
}

// MARK: - Debug Command Extension

extension AccessibilityTreeDumper {
    /// Führt Diagnose aus und printet Report
    static func runDiagnostic(toFile path: String? = nil) {
        let dumper = AccessibilityTreeDumper()
        let (elements, stats, appInfo) = dumper.dumpFrontmostApp(maxDepth: 50)

        if let path {
            let json = dumper.exportJSON(elements: elements, stats: stats, appInfo: appInfo)
            do {
                try json.write(toFile: path, atomically: true, encoding: .utf8)
                emit("Exported to: \(path)")
            } catch {
                emit("Failed to write: \(error)")
            }
        }

        dumper.printReport(elements: elements, stats: stats, appInfo: appInfo)
    }
}
