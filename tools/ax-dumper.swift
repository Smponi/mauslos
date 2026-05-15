#!/usr/bin/env swift
//
//  ax-dumper.swift
//  Standalone Accessibility Tree Dumper for debugging Electron apps
//
//  Usage: swift tools/ax-dumper.swift [maxDepth]
//  Example: swift tools/ax-dumper.swift 50
//
//  Focus VS Code or Firefox BEFORE running this script!
//

import ApplicationServices
import Cocoa
import Foundation

// MARK: - DumpedElement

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
    let path: [String] // Role path from root
    let isClickable: Bool
}

// MARK: - DumpStats

struct DumpStats {
    var totalElements = 0
    var maxDepth = 0
    var roleCount: [String: Int] = [:]
    var elementsWithActions = 0
    var elementsWithChildren = 0
    var elementsWithVisibleChildren = 0
    var emptyChildrenButVisibleChildren = 0
    var clickableElements = 0

    // Depth analysis for clickable elements
    var clickableDepths: [Int] = []
    var depthToWebArea: Int?
    var clickableByDepth: [Int: Int] = [:] // depth -> count
    var deepestClickablePaths: [(depth: Int, path: [String], label: String)] = []
}

// MARK: - Helper Functions

func getString(_ element: AXUIElement, _ attribute: String) -> String? {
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

func getFrame(of element: AXUIElement) -> CGRect? {
    var posVal: CGPoint = .zero
    var sizeVal: CGSize = .zero

    // Try AXFrame first
    var frameRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(element, "AXFrame" as CFString, &frameRef) == .success,
       let frameRef, CFGetTypeID(frameRef) == AXValueGetTypeID() {
        var rect: CGRect = .zero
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
    AXValueGetValue(posRef as! AXValue, .cgPoint, &posVal)

    guard let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
        return nil
    }
    AXValueGetValue(sizeRef as! AXValue, .cgSize, &sizeVal)

    return CGRect(origin: posVal, size: sizeVal)
}

func isClickable(role: String, subrole: String, actions: [String]) -> Bool {
    let alwaysClickableRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
        "AXMenuItem", "AXTabButton",
        "AXOutlineRow", "AXTreeItem", "AXListItem",
        "AXTab", "AXTabGroup", "AXDisclosureTriangle",
        "AXComboBox", "AXIncrementor", "AXColorWell",
    ]

    if alwaysClickableRoles.contains(role) {
        return true
    }
    if ["AXCloseButton", "AXMinimizeButton", "AXFullScreenButton"].contains(subrole) {
        return true
    }

    let clickableActions: Set = [
        "AXPress", "AXShowMenu", "AXPick", "AXConfirm",
        "AXOpen", "AXCancel", "AXRaise", "AXShowAlternateUI",
    ]

    return actions.contains { clickableActions.contains($0) }
}

// MARK: - Recursive Scanner

func dumpRecursively(
    element: AXUIElement,
    depth: Int,
    maxDepth: Int,
    path: [String],
    into elements: inout [DumpedElement],
    stats: inout DumpStats
) {
    guard depth < maxDepth else {
        return
    }

    stats.totalElements += 1
    stats.maxDepth = max(stats.maxDepth, depth)

    // All available attributes
    var attrNamesRef: CFArray?
    AXUIElementCopyAttributeNames(element, &attrNamesRef)
    let allAttributes = (attrNamesRef as? [String]) ?? []

    // Standard attributes
    let role = getString(element, kAXRoleAttribute) ?? ""
    let subrole = getString(element, kAXSubroleAttribute) ?? ""
    let title = getString(element, kAXTitleAttribute)
    let description = getString(element, kAXDescriptionAttribute)
    let value = getString(element, kAXValueAttribute)

    let frame = getFrame(of: element)

    // Track path
    let currentPath = path + [role.isEmpty ? "?" : role]

    // Track depth to AXWebArea
    if role == "AXWebArea" && stats.depthToWebArea == nil {
        stats.depthToWebArea = depth
    }

    // Actions
    var actionsRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, "AXActions" as CFString, &actionsRef)
    let actions = (actionsRef as? [String]) ?? []
    if !actions.isEmpty {
        stats.elementsWithActions += 1
    }

    // AXChildren (what scanner uses)
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    let children = (childrenRef as? [AXUIElement]) ?? []
    let childCount = children.count
    if childCount > 0 {
        stats.elementsWithChildren += 1
    }

    // AXVisibleChildren (alternative)
    var visibleChildrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, "AXVisibleChildren" as CFString, &visibleChildrenRef)
    let visibleChildren = (visibleChildrenRef as? [AXUIElement]) ?? []
    let visibleChildCount = visibleChildren.count
    if visibleChildCount > 0 {
        stats.elementsWithVisibleChildren += 1
    }

    // Critical: AXChildren empty but AXVisibleChildren present
    if childCount == 0 && visibleChildCount > 0 {
        stats.emptyChildrenButVisibleChildren += 1
    }

    // Check clickability
    let clickable = isClickable(role: role, subrole: subrole, actions: actions)
    if clickable {
        stats.clickableElements += 1
        stats.clickableDepths.append(depth)
        stats.clickableByDepth[depth, default: 0] += 1

        // Track deepest clickable paths (keep top 10)
        let label = title ?? description ?? value ?? role
        if stats.deepestClickablePaths.count < 10 || depth > (stats.deepestClickablePaths.last?.depth ?? 0) {
            stats.deepestClickablePaths.append((depth: depth, path: currentPath, label: label))
            stats.deepestClickablePaths.sort { $0.depth > $1.depth }
            if stats.deepestClickablePaths.count > 10 {
                stats.deepestClickablePaths.removeLast()
            }
        }
    }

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
        path: currentPath,
        isClickable: clickable
    )
    elements.append(dumped)

    // Recurse - use AXChildren, fallback to AXVisibleChildren
    var childrenToScan = children
    if childrenToScan.isEmpty && !visibleChildren.isEmpty {
        childrenToScan = visibleChildren
    }

    for child in childrenToScan {
        dumpRecursively(
            element: child,
            depth: depth + 1,
            maxDepth: maxDepth,
            path: currentPath,
            into: &elements,
            stats: &stats
        )
    }
}

// MARK: - Output Helper

var outputLines: [String] = []

func output(_ text: String = "") {
    print(text)
    outputLines.append(text)
}

func saveOutput() {
    let content = outputLines.joined(separator: "\n")
    let path = "/tmp/ax-dump.txt"
    do {
        try content.write(toFile: path, atomically: true, encoding: .utf8)
        print("\n[Saved to \(path)]")
    } catch {
        print("\n[Failed to save: \(error)]")
    }
}

// MARK: - Main

func main() {
    let maxDepth = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 50 : 50

    guard let frontApp = NSWorkspace.shared.frontmostApplication else {
        output("ERROR: No frontmost application")
        exit(1)
    }

    let bundleID = frontApp.bundleIdentifier ?? "unknown"
    let appName = frontApp.localizedName ?? "Unknown"
    let appInfo = "\(appName) (\(bundleID)) - PID: \(frontApp.processIdentifier)"

    output("\n" + String(repeating: "=", count: 80))
    output("ACCESSIBILITY TREE DUMP")
    output("App: \(appInfo)")
    output("Max Depth: \(maxDepth)")
    output(String(repeating: "=", count: 80))

    let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

    var elements: [DumpedElement] = []
    var stats = DumpStats()

    // Try windows first
    var windowsRef: CFTypeRef?
    AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)

    if let windows = windowsRef as? [AXUIElement], !windows.isEmpty {
        output("\nFound \(windows.count) window(s)")
        for (idx, window) in windows.enumerated() {
            output("--- Scanning Window \(idx + 1) ---")
            dumpRecursively(element: window, depth: 0, maxDepth: maxDepth, path: [], into: &elements, stats: &stats)
        }
    } else {
        output("\nNo AXWindows found, scanning app root directly")
        dumpRecursively(element: appElement, depth: 0, maxDepth: maxDepth, path: [], into: &elements, stats: &stats)
    }

    // Statistics
    output("\n--- STATISTICS ---")
    output("Total elements scanned: \(stats.totalElements)")
    output("Max depth reached: \(stats.maxDepth)")
    output("Elements with AXActions: \(stats.elementsWithActions)")
    output("Elements with AXChildren: \(stats.elementsWithChildren)")
    output("Elements with AXVisibleChildren: \(stats.elementsWithVisibleChildren)")
    output("CRITICAL - Empty AXChildren but has AXVisibleChildren: \(stats.emptyChildrenButVisibleChildren)")
    output("Clickable elements (by scanner logic): \(stats.clickableElements)")

    // Depth analysis
    output("\n--- DEPTH ANALYSIS FOR CLICKABLE ELEMENTS ---")
    if let webAreaDepth = stats.depthToWebArea {
        output("AXWebArea found at depth: \(webAreaDepth)")
        output("  → With WebArea optimization, effective depth starts at 0 from there")
    } else {
        output("No AXWebArea found (not an Electron/web app)")
    }

    if !stats.clickableDepths.isEmpty {
        let minDepth = stats.clickableDepths.min() ?? 0
        let maxClickableDepth = stats.clickableDepths.max() ?? 0
        let avgDepth = Double(stats.clickableDepths.reduce(0, +)) / Double(stats.clickableDepths.count)

        output("\nClickable elements depth:")
        output("  Min: \(minDepth)")
        output("  Max: \(maxClickableDepth)")
        output("  Avg: \(String(format: "%.1f", avgDepth))")

        // Effective depth (relative to WebArea)
        if let webAreaDepth = stats.depthToWebArea {
            let effectiveMax = maxClickableDepth - webAreaDepth
            let effectiveAvg = avgDepth - Double(webAreaDepth)
            output("\nEffective depth (from AXWebArea):")
            output("  Max: \(effectiveMax)")
            output("  Avg: \(String(format: "%.1f", effectiveAvg))")
            output("  → Recommended hintScanningDepth: \(effectiveMax + 2) (with WebArea optimization)")
        } else {
            output("\n  → Recommended hintScanningDepth: \(maxClickableDepth + 2)")
        }

        output("\nClickable elements by depth:")
        for depth in stats.clickableByDepth.keys.sorted() {
            let count = stats.clickableByDepth[depth]!
            let bar = String(repeating: "█", count: min(count, 50))
            let depthLabel = stats.depthToWebArea
                .map { depth >= $0 ? "  \(depth) (web+\(depth - $0))" : "  \(depth)" } ?? "  \(depth)"
            output("\(depthLabel): \(bar) \(count)")
        }
    }

    // Deepest clickable element - full details
    if let deepest = elements.filter({ $0.isClickable }).max(by: { $0.depth < $1.depth }) {
        output("\n--- DEEPEST CLICKABLE ELEMENT (FULL DETAILS) ---")
        let effectiveDepth = stats.depthToWebArea.map { deepest.depth - $0 } ?? deepest.depth
        output("Depth: \(deepest.depth) (effective from WebArea: \(effectiveDepth))")
        output("Role: \(deepest.role)\(deepest.subrole.isEmpty ? "" : " / \(deepest.subrole)")")
        output("Title: \(deepest.title ?? "(none)")")
        output("Description: \(deepest.description ?? "(none)")")
        output("Value: \(deepest.value ?? "(none)")")
        if let frame = deepest.frame {
            output(
                "Frame: x=\(Int(frame.origin.x)), y=\(Int(frame.origin.y)), w=\(Int(frame.width)), h=\(Int(frame.height))"
            )
        } else {
            output("Frame: (none)")
        }
        output("Actions: \(deepest.actions.isEmpty ? "(none)" : deepest.actions.joined(separator: ", "))")
        output("Children: \(deepest.childCount), VisibleChildren: \(deepest.visibleChildCount)")
        output("Full Path (\(deepest.path.count) levels):")
        for (idx, role) in deepest.path.enumerated() {
            let indent = String(repeating: "  ", count: idx)
            let marker = idx == deepest.path.count - 1 ? "→ " : "  "
            output("\(indent)\(marker)[\(idx)] \(role)")
        }
    }

    // Sample element at each depth level
    output("\n--- SAMPLE CLICKABLE ELEMENT PER DEPTH ---")
    var seenDepths: Set<Int> = []
    let clickableSorted = elements.filter { $0.isClickable }.sorted { $0.depth < $1.depth }

    for el in clickableSorted {
        guard !seenDepths.contains(el.depth) else {
            continue
        }
        seenDepths.insert(el.depth)

        let effectiveDepth = stats.depthToWebArea.map { el.depth - $0 } ?? el.depth
        let label = el.title ?? el.description ?? el.value ?? "(no label)"
        let frameStr = el.frame.map { "\(Int($0.width))x\(Int($0.height))" } ?? "?"
        let pathSuffix = el.path.suffix(3).joined(separator: "→")

        output("Depth \(String(format: "%2d", el.depth)) (eff: \(String(format: "%2d", effectiveDepth))): " +
            "[\(el.role)] \"\(label.prefix(30))\" (\(frameStr)) via \(pathSuffix)")
    }

    // Deepest clickable paths
    if !stats.deepestClickablePaths.isEmpty {
        output("\n--- TOP 10 DEEPEST CLICKABLE ELEMENTS ---")
        for (idx, item) in stats.deepestClickablePaths.prefix(10).enumerated() {
            let effectiveDepth = stats.depthToWebArea.map { item.depth - $0 } ?? item.depth
            output("\(idx + 1). Depth \(item.depth) (effective: \(effectiveDepth)) - \"\(item.label.prefix(40))\"")
            output("   Path: \(item.path.suffix(6).joined(separator: " → "))")
        }
    }

    // Pattern analysis: What role sequences lead to deep clickable elements?
    output("\n--- PATTERN ANALYSIS ---")
    var pathPatterns: [String: Int] = [:]
    for item in stats.deepestClickablePaths {
        // Get last 3 roles before the clickable element
        let relevantPath = item.path.suffix(4).dropLast()
        if relevantPath.count >= 2 {
            let pattern = relevantPath.joined(separator: " → ")
            pathPatterns[pattern, default: 0] += 1
        }
    }

    if !pathPatterns.isEmpty {
        output("Common parent patterns for deep clickable elements:")
        for (pattern, count) in pathPatterns.sorted(by: { $0.value > $1.value }).prefix(5) {
            output("  \(pattern) (\(count)x)")
        }
    }

    // Suggest optimizations
    output("\n--- OPTIMIZATION SUGGESTIONS ---")
    if let webAreaDepth = stats.depthToWebArea {
        if webAreaDepth > 5 {
            output("✓ WebArea at depth \(webAreaDepth) - WebArea optimization saves \(webAreaDepth) levels")
        }
    }

    // Check for repeated wrapper patterns
    let clickableElements = elements.filter { $0.isClickable }
    var wrapperRoles: [String: Int] = [:]
    for el in clickableElements {
        for role in el.path.dropLast() {
            if role == "AXGroup" || role == "AXGenericElement" {
                wrapperRoles[role, default: 0] += 1
            }
        }
    }

    for (role, count) in wrapperRoles.sorted(by: { $0.value > $1.value }) {
        if count > 10 {
            output("• \(role) appears \(count) times in paths - potential skip target")
        }
    }

    output("\n--- ROLE DISTRIBUTION (top 30) ---")
    let sortedRoles = stats.roleCount.sorted { $0.value > $1.value }
    for (role, count) in sortedRoles.prefix(30) {
        let clickable = isClickable(role: role, subrole: "", actions: []) ? " [CLICKABLE]" : ""
        output("  \(role): \(count)\(clickable)")
    }

    // Show elements with AXPress action but generic role
    let webElements = elements.filter { el in
        let genericRoles = ["AXGroup", "AXStaticText", "AXImage", "AXGenericElement"]
        return genericRoles.contains(el.role) && el.actions.contains("AXPress")
    }
    if !webElements.isEmpty {
        output("\n--- WEB/ELECTRON CLICKABLE ELEMENTS (generic role + AXPress) ---")
        output("Found \(webElements.count) elements")
        for el in webElements.prefix(20) {
            let frameStr = el.frame
                .map { "(\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height)))" } ?? "no-frame"
            let titleStr = el.title ?? el.description ?? el.value ?? "no-label"
            output("  \(el.role) \(frameStr) - \"\(titleStr.prefix(40))\"")
        }
    }

    // Critical issue detection
    if stats.emptyChildrenButVisibleChildren > 0 {
        output("\n" + String(repeating: "!", count: 80))
        output("CRITICAL FINDING: \(stats.emptyChildrenButVisibleChildren) elements have empty AXChildren")
        output("but contain AXVisibleChildren. The current scanner MISSES these!")
        output(String(repeating: "!", count: 80))

        let problematic = elements.filter { $0.childCount == 0 && $0.visibleChildCount > 0 }
        output("\nProblematic elements (first 10):")
        for el in problematic.prefix(10) {
            let frameStr = el.frame.map { "(\(Int($0.origin.x)),\(Int($0.origin.y)))" } ?? "no-frame"
            output("  \(el.role) at \(frameStr) - visibleChildren=\(el.visibleChildCount)")
        }
    }

    // Depth analysis
    let deepElements = elements.filter { $0.depth >= 15 }
    if !deepElements.isEmpty {
        output("\n--- DEEP ELEMENTS (depth >= 15) ---")
        output("Found \(deepElements.count) elements at depth 15+")
        let maxEl = deepElements.max(by: { $0.depth < $1.depth })
        if let maxEl {
            output("Deepest element at depth \(maxEl.depth): \(maxEl.role)")
        }

        // Count clickable at deep depths
        let deepClickable = deepElements.filter { isClickable(role: $0.role, subrole: $0.subrole, actions: $0.actions) }
        output("Clickable elements at depth >= 15: \(deepClickable.count)")

        if stats.maxDepth >= 15 && !deepClickable.isEmpty {
            output("\nWARNING: Clickable elements exist beyond default scan depth (15)!")
            output("Consider increasing hintScanningDepth in settings.")
        }
    }

    output("\n" + String(repeating: "=", count: 80))
    output("DONE")

    // Save to file
    saveOutput()
}

main()
