import ApplicationServices
import Cocoa

// MARK: - ScrollAreaScanner

/// Scans AX tree for scrollable areas in the frontmost application.
/// Mirrors ConcurrentAccessibilityScanner's browser support:
/// 1. Sets AXManualAccessibility (Electron) + AXEnhancedUserInterface (Firefox/Safari)
/// 2. Finds AXWebArea containers first, then scans into them with reset depth
/// 3. Detects scrollability via role matching AND scroll bar probing
class ScrollAreaScanner {
    // MARK: - Lifecycle

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
    }

    // MARK: - Internal

    /// Scan for visible scroll areas, returning HintableElements with generated hints.
    func scanScrollAreas() async -> [HintableElement] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return []
        }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        let bundleID = frontApp.bundleIdentifier

        // Critical: Enable accessibility for browsers/Electron (they hide AX tree by default)
        enableAccessibilityIfNeeded(app: frontApp, element: appElement)

        let screenFrame = await MainActor.run {
            NSScreen.screens.reduce(CGRect.zero) { $0.union($1.frame) }
        }

        // Get windows
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXWindows, &windowsRef)

        guard let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            var results: [ScrollArea] = []
            scanWindow(root: appElement, bundleID: bundleID, into: &results, screenFrame: screenFrame)
            return buildElements(from: results)
        }

        // Parallel scan per window
        let areas = await withTaskGroup(of: [ScrollArea].self) { group in
            for window in windows {
                let sf = screenFrame
                let bid = bundleID
                group.addTask {
                    var results: [ScrollArea] = []
                    self.scanWindow(root: window, bundleID: bid, into: &results, screenFrame: sf)
                    return results
                }
            }

            var all: [ScrollArea] = []
            for await result in group {
                all.append(contentsOf: result)
            }
            return all
        }

        return buildElements(from: areas)
    }

    // MARK: - Private

    private struct ScrollArea {
        let element: AXUIElement
        let frame: CGRect
        let role: String
    }

    // MARK: - Browser/Electron Support

    /// Cache to avoid repeated attribute calls per PID
    private static var enabledApps: Set<pid_t> = []

    private let settings: SettingsProviding

    private let kAXWindows = "AXWindows" as CFString
    private let kAXChildren = kAXChildrenAttribute as CFString
    private let kAXRole = kAXRoleAttribute as CFString

    /// Roles that are inherently scrollable
    private let scrollableRoles: Set = [
        "AXScrollArea", "AXList", "AXOutline", "AXTable", "AXTextArea",
    ]

    /// Scroll actions exposed by Chromium/Electron even without native scroll bars
    private let scrollActions: Set = [
        "AXScrollUpByPage", "AXScrollDownByPage",
        "AXScrollLeftByPage", "AXScrollRightByPage",
    ]

    private let ignoreRoles: Set = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler",
        "AXValueIndicator",
    ]

    private let maxDepth = 25
    private let childrenLimit = 50
    private let maxResults = 50
    private let minSize: CGFloat = 50

    // MARK: - Window Scan (mirrors ConcurrentAccessibilityScanner pattern)

    /// Scans a window for scroll areas. For browser/Electron apps, finds AXWebArea first
    /// then scans into it with reset depth (skipping 10+ wrapper layers).
    private func scanWindow(
        root: AXUIElement,
        bundleID: String?,
        into results: inout [ScrollArea],
        screenFrame: CGRect
    ) {
        // Step 1: Find AXWebArea elements (browser/Electron web content containers)
        let isKnownElectron = KnownElectronApps.isKnown(bundleID)
        let initialSearchDepth = isKnownElectron ? 5 : 15
        var webAreas = findWebAreas(in: root, maxSearchDepth: initialSearchDepth)

        // Fallback for known Electron apps if fast path missed
        if webAreas.isEmpty && isKnownElectron {
            webAreas = findWebAreas(in: root, maxSearchDepth: 15)
        }

        if !webAreas.isEmpty {
            // Scan web content with reset depth (the actual scrollable divs are in here)
            for webArea in webAreas {
                let beforeCount = results.count
                scanRecursively(
                    element: webArea, into: &results, depth: 0,
                    screenFrame: screenFrame, isWebContent: true
                )
                // Fallback: if nothing found inside web area, use WebArea itself as scroll target.
                // CGEvent scroll wheel works at any point in web content.
                if results.count == beforeCount,
                   let frame = getFrame(webArea), frame.width >= minSize, frame.height >= minSize {
                    results.append(ScrollArea(element: webArea, frame: frame, role: "AXWebArea"))
                }
            }
            // Also scan non-web parts (native scroll areas in toolbars, sidebars)
            scanRecursively(
                element: root, into: &results, depth: 0,
                screenFrame: screenFrame, skipWebAreas: true
            )
        } else {
            // Native app — scan from root
            scanRecursively(element: root, into: &results, depth: 0, screenFrame: screenFrame)
        }
    }

    // MARK: - Find WebAreas (copied from ConcurrentAccessibilityScanner)

    /// Fast search for AXWebArea elements (Electron/Chromium web content containers).
    /// These are the entry points to actual web content, buried under 10+ wrapper layers.
    private func findWebAreas(
        in element: AXUIElement,
        maxSearchDepth: Int,
        currentDepth: Int = 0
    )
        -> [AXUIElement] {
        guard currentDepth < maxSearchDepth else {
            return []
        }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRole, &roleRef)
        let role = roleRef as? String ?? ""

        if role == "AXWebArea" {
            return [element]
        }

        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else {
            return []
        }

        var webAreas: [AXUIElement] = []
        for child in children {
            webAreas.append(contentsOf: findWebAreas(
                in: child, maxSearchDepth: maxSearchDepth, currentDepth: currentDepth + 1
            ))
        }
        return webAreas
    }

    // MARK: - Recursive Scan

    private func scanRecursively(
        element: AXUIElement,
        into results: inout [ScrollArea],
        depth: Int,
        screenFrame: CGRect,
        isWebContent: Bool = false,
        skipWebAreas: Bool = false
    ) {
        guard depth < maxDepth, results.count < maxResults else {
            return
        }

        // Batch fetch: role, position, size, hidden, children
        var rawValues: CFArray?
        AXUIElementCopyMultipleAttributeValues(
            element,
            [
                kAXRoleAttribute,
                kAXPositionAttribute,
                kAXSizeAttribute,
                "AXHidden",
                kAXChildrenAttribute,
            ] as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0),
            &rawValues
        )

        // If batch fails entirely, still try to get children
        guard let rawValues else {
            recurseChildren(
                of: element,
                into: &results,
                depth: depth,
                screenFrame: screenFrame,
                isWebContent: isWebContent,
                skipWebAreas: skipWebAreas
            )
            return
        }
        let values = rawValues as NSArray
        guard values.count == 5 else {
            recurseChildren(
                of: element,
                into: &results,
                depth: depth,
                screenFrame: screenFrame,
                isWebContent: isWebContent,
                skipWebAreas: skipWebAreas
            )
            return
        }

        // [0] Role — optional; don't skip subtree on missing role
        let role = values[0] as? String
        if let role, ignoreRoles.contains(role) {
            return
        }
        if let role, skipWebAreas && role == "AXWebArea" {
            return
        }

        // [3] Hidden
        if let hidden = values[3] as? Bool, hidden {
            return
        }

        // [1,2] Frame — optional
        let frame = extractFrame(pos: values[1], size: values[2])

        // Evaluate scrollability if we have a valid visible frame
        if let frame, frame.width >= minSize, frame.height >= minSize,
           frame.intersects(screenFrame) {
            let roleName = role ?? "AXUnknown"

            if scrollableRoles.contains(roleName) {
                results.append(ScrollArea(element: element, frame: frame, role: roleName))
            } else if hasScrollBars(element) {
                // Universal: any element with scroll bars is scrollable
                // This catches browser divs (AXGroup), Firefox, Electron, etc.
                results.append(ScrollArea(element: element, frame: frame, role: roleName))
            } else if isWebContent, hasScrollActions(element) {
                // Chromium/Electron: scroll actions without native scroll bars
                results.append(ScrollArea(element: element, frame: frame, role: roleName))
            } else if isWebContent, let children = values[4] as? [AXUIElement],
                      isLikelyScrollableWebContainer(role: roleName, frame: frame, children: children) {
                // Heuristic: large web container with many children (virtualized list/editor)
                results.append(ScrollArea(element: element, frame: frame, role: roleName))
            }
        }

        // Depth handling for web content: don't count wrapper elements (AXGroup, AXGenericElement)
        // Same pattern as ConcurrentAccessibilityScanner
        let isContainerRole = isWebContent && (role == "AXGroup" || role == "AXGenericElement")
        let nextDepth = isContainerRole ? depth : depth + 1

        // [4] Recurse children
        if let children = values[4] as? [AXUIElement] {
            let limit = min(children.count, childrenLimit)
            for i in 0..<limit {
                guard results.count < maxResults else {
                    break
                }
                scanRecursively(
                    element: children[i], into: &results, depth: nextDepth,
                    screenFrame: screenFrame, isWebContent: isWebContent, skipWebAreas: skipWebAreas
                )
            }
        } else {
            recurseChildren(
                of: element,
                into: &results,
                depth: depth,
                screenFrame: screenFrame,
                isWebContent: isWebContent,
                skipWebAreas: skipWebAreas
            )
        }
    }

    // MARK: - Helpers

    private func extractFrame(pos: Any, size: Any) -> CGRect? {
        guard let posObj = pos as AnyObject?,
              CFGetTypeID(posObj) == AXValueGetTypeID(),
              let sizeObj = size as AnyObject?,
              CFGetTypeID(sizeObj) == AXValueGetTypeID()
        else {
            return nil
        }

        var posVal = CGPoint.zero
        var sizeVal = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(posObj as! AXValue, .cgPoint, &posVal)
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeObj as! AXValue, .cgSize, &sizeVal)
        return CGRect(origin: posVal, size: sizeVal)
    }

    /// Fallback children fetch when batch API didn't return them.
    private func recurseChildren(
        of element: AXUIElement,
        into results: inout [ScrollArea],
        depth: Int,
        screenFrame: CGRect,
        isWebContent: Bool = false,
        skipWebAreas: Bool = false
    ) {
        var childrenRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard err == .success, let children = childrenRef as? [AXUIElement] else {
            return
        }

        let limit = min(children.count, childrenLimit)
        for i in 0..<limit {
            guard results.count < maxResults else {
                break
            }
            scanRecursively(
                element: children[i], into: &results, depth: depth + 1,
                screenFrame: screenFrame, isWebContent: isWebContent, skipWebAreas: skipWebAreas
            )
        }
    }

    /// Check if element has vertical or horizontal scroll bars.
    /// Universal scrollability signal — works across all apps/frameworks.
    private func hasScrollBars(_ element: AXUIElement) -> Bool {
        var vScrollRef: CFTypeRef?
        let vResult = AXUIElementCopyAttributeValue(
            element, "AXVerticalScrollBar" as CFString, &vScrollRef
        )
        if vResult == .success, vScrollRef != nil {
            return true
        }

        var hScrollRef: CFTypeRef?
        let hResult = AXUIElementCopyAttributeValue(
            element, "AXHorizontalScrollBar" as CFString, &hScrollRef
        )
        return hResult == .success && hScrollRef != nil
    }

    /// Check if element exposes scroll actions (Chromium/Electron web content).
    /// Works even when no AXVerticalScrollBar attribute exists.
    /// Note: Actions use AXUIElementCopyActionNames, not CopyAttributeValue.
    private func hasScrollActions(_ element: AXUIElement) -> Bool {
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
              let actions = actionsRef as? [String]
        else {
            return false
        }
        return !scrollActions.isDisjoint(with: actions)
    }

    /// Heuristic: large web container with many children → likely virtualized scrollable list/editor.
    private func isLikelyScrollableWebContainer(
        role: String, frame: CGRect, children: [AXUIElement]
    )
        -> Bool {
        guard role == "AXGroup" || role == "AXGenericElement",
              frame.width >= 200, frame.height >= 200,
              children.count >= 15
        else {
            return false
        }
        return true
    }

    /// Extract frame from a single element (position + size).
    private func getFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success
        else {
            return nil
        }
        return extractFrame(pos: posRef as Any, size: sizeRef as Any)
    }

    /// Enables accessibility for browsers and Electron apps.
    /// - Electron/Chromium: AXManualAccessibility (builds AX tree)
    /// - Firefox/Safari: AXEnhancedUserInterface (exposes web content AX tree)
    private func enableAccessibilityIfNeeded(app: NSRunningApplication, element: AXUIElement) {
        let pid = app.processIdentifier
        guard !Self.enabledApps.contains(pid) else {
            return
        }
        guard settings.electronAccessibilityEnabled else {
            return
        }

        Self.enabledApps.insert(pid)
        let bundleID = app.bundleIdentifier ?? "unknown"

        // AXManualAccessibility — Electron/Chromium apps
        let manualResult = AXUIElementSetAttributeValue(
            element, "AXManualAccessibility" as CFString, true as CFTypeRef
        )
        if manualResult == .success {
            logDebug(.scrollMode, "AXManualAccessibility set for \(bundleID)")
        }

        // AXEnhancedUserInterface — Firefox, Safari, and other browsers
        let enhancedResult = AXUIElementSetAttributeValue(
            element, "AXEnhancedUserInterface" as CFString, true as CFTypeRef
        )
        if enhancedResult == .success {
            logDebug(.scrollMode, "AXEnhancedUserInterface set for \(bundleID)")
        }
    }

    // MARK: - Dedup & Hint Generation

    private func buildElements(from areas: [ScrollArea]) -> [HintableElement] {
        guard !areas.isEmpty else {
            return []
        }

        var unique: [ScrollArea] = []
        let sorted = areas.sorted { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }

        for area in sorted {
            let isDuplicate = unique.contains { existing in
                let dist = abs(existing.frame.midX - area.frame.midX) +
                    abs(existing.frame.midY - area.frame.midY)
                return dist < 20
            }
            if !isDuplicate {
                unique.append(area)
            }
        }

        let chars = Array(UserSettings.shared.hintCharacters.isEmpty
            ? "asdfghjkl" : UserSettings.shared.hintCharacters.lowercased())
        var hints: [String] = []
        let count = unique.count

        if count <= chars.count {
            hints = chars.prefix(count).map { String($0) }
        } else {
            for c1 in chars {
                for c2 in chars {
                    hints.append("\(c1)\(c2)")
                    if hints.count >= count {
                        break
                    }
                }
                if hints.count >= count {
                    break
                }
            }
        }

        return zip(unique, hints).map { area, hint in
            let desc = area.role.replacingOccurrences(of: "AX", with: "")
            return HintableElement(
                elementRef: AXElementRef(area.element),
                frame: area.frame,
                hint: hint,
                description: desc,
                displayText: desc,
                isTextElement: false,
                role: area.role
            )
        }
    }
}
