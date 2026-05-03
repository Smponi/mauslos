//
//  ConcurrentAccessibilityScanner.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import ApplicationServices
import Cocoa

// MARK: - ConcurrentAccessibilityScanner

class ConcurrentAccessibilityScanner {
    // MARK: - Lifecycle

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
    }

    // MARK: - Internal

    /// Hauptfunktion (Async!)
    func scanClickableElements() async -> [HintableElement] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return []
        }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        let bundleID = frontApp.bundleIdentifier

        // Enable accessibility for Electron/Chromium apps (they disable it by default)
        // This sets AXManualAccessibility which triggers Electron to build its AX tree
        // See: https://www.electronjs.org/docs/latest/tutorial/accessibility
        enableAccessibilityForElectronIfNeeded(app: frontApp, element: appElement)

        // Cache full desktop geometry once — avoids NSScreen access from worker tasks.
        let screenFrames = await MainActor.run { ScreenGeometry.screenFrames() }
        let screenFrame = ScreenGeometry.desktopFrame(for: screenFrames)

        // 1. Fenster holen
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXWindows, &windowsRef)

        guard let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            // Fallback: Wenn keine Windows API unterstützt wird, scannen wir Root synchron (selten)
            return await scanTree(root: appElement, bundleID: bundleID, screenFrame: screenFrame)
        }

        // 2. Parallelisierung: Jedes Fenster in einem eigenen Task scannen
        return await withTaskGroup(of: [HintableElement].self) { group in
            for window in windows {
                let sf = screenFrame
                group.addTask {
                    await self.scanTree(root: window, bundleID: bundleID, screenFrame: sf)
                }
            }

            var allElements: [HintableElement] = []
            for await result in group {
                allElements.append(contentsOf: result)
            }

            // 3. Deduplizieren und Labels generieren
            return postProcess(elements: allElements)
        }
    }

    // MARK: - Element Resolution (for lightweight cache)

    /// Resolves an AXUIElement at a cached position
    /// Used when user selects a hint from the lightweight cache
    /// Returns nil if element moved or role doesn't match
    func resolveElement(at entry: CachedHintEntry) -> AXUIElement? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

        // Try to find element at the cached position
        var elementRef: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(
            appElement,
            Float(entry.centerPoint.x),
            Float(entry.centerPoint.y),
            &elementRef
        )

        guard result == .success, let element = elementRef else {
            logDebug(.hintMode, "Element resolution failed: no element at position")
            return nil
        }

        // Verify role matches (element may have changed)
        let currentRole = element.roleString()
        if !entry.role.isEmpty && currentRole != entry.role {
            // Role mismatch - element likely changed
            logDebug(.hintMode, "Element resolution failed: role mismatch (\(currentRole) vs \(entry.role))")
            return nil
        }

        return element
    }

    // MARK: - Private

    // MARK: - Electron/Chromium Support

    /// Cache to track which apps we've already enabled accessibility for
    /// (to avoid setting it repeatedly on every scan)
    private static var enabledApps: Set<pid_t> = []

    /// Injected dependency
    private let settings: SettingsProviding

    // Cache für Attribut-Namen (String-Erzeugung sparen)
    private let kAXRole = kAXRoleAttribute as CFString
    private let kAXSubrole = kAXSubroleAttribute as CFString
    private let kAXHidden = "AXHidden" as CFString
    private let kAXWindows = "AXWindows" as CFString
    private let kAXChildren = kAXChildrenAttribute as CFString
    private let kAXPosition = kAXPositionAttribute as CFString
    private let kAXSize = kAXSizeAttribute as CFString
    private let kAXActions = "AXActions" as CFString

    private let threshold = 5

    /// Max clickable elements to collect — bounds total work.
    /// 300 is more than enough for any screen; prevents runaway scans in heavy apps.
    private let maxElements = 300

    /// Max children to scan per container node — prevents explosion in tables/outlines
    /// with hundreds of rows (Xcode file navigator, large lists, etc.)
    private let maxChildrenPerNode = 50

    /// Diese Rollen betrachten wir als "Leaf Nodes". Wir schauen NICHT in sie hinein.
    /// Das spart massiv Zeit (z.B. Text in Buttons ignorieren).
    /// Note: We DO recurse into AXOutlineRow, AXTreeItem, AXListItem because Electron
    /// apps often nest clickable elements inside these containers.
    private let stopRecursionRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
        "AXTextArea", // Code editors (Xcode etc.) — thousands of AXStaticText children per editor
    ]

    /// Roles to skip entirely — never contain clickable content.
    /// Instance property to avoid recreating Set on every recursive call.
    private let ignoreRoles: Set = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler",
        "AXValueIndicator", "AXMatte", "AXLayoutArea", "AXLayoutItem",
    ]

    /// Roles always considered clickable (no actions IPC needed)
    private let alwaysClickableRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
        "AXMenuItem", "AXTabButton",
        "AXOutlineRow", "AXTreeItem", "AXListItem",
        "AXTab", "AXTabGroup", "AXDisclosureTriangle",
        "AXComboBox", "AXIncrementor", "AXColorWell",
    ]

    /// Actions that indicate clickability
    private let clickableActions: Set = [
        "AXPress", "AXShowMenu", "AXPick", "AXConfirm",
        "AXOpen", "AXCancel", "AXRaise", "AXShowAlternateUI",
    ]

    /// Web content roles that need action check for clickability
    private let webContentRoles: Set = [
        "AXGroup", "AXImage", "AXStaticText",
        "AXCell", "AXRow",
        "AXHeading", "AXParagraph",
        "AXGenericElement", "AXWebArea",
        "AXOutline", "AXList", "AXTree",
    ]

    /// Text-based roles for hint label display
    private let textRoles: Set = [
        "AXStaticText", "AXLink", "AXButton", "AXMenuItem",
        "AXOutlineRow", "AXTreeItem", "AXListItem", "AXCell",
    ]

    /// Scroll container roles whose frame defines a viewport clip rect.
    /// Children outside this rect are scrolled out of view → skip entire subtrees.
    private let scrollContainerRoles: Set = [
        "AXScrollArea", "AXList", "AXOutline", "AXTable",
    ]

    private func scanTree(root: AXUIElement, bundleID: String? = nil, screenFrame: CGRect) async -> [HintableElement] {
        var results: [HintableElement] = []
        let maxDepth = settings.hintScanningDepth

        // Optimization: Find AXWebArea elements and scan them with reset depth
        // This skips Electron/Chromium wrapper layers (~10 levels) and starts fresh at web content
        // Fast path for known Electron apps: search only 5 levels first
        let isKnownElectron = KnownElectronApps.isKnown(bundleID)
        let initialSearchDepth = isKnownElectron ? 5 : 15
        var webAreas = findWebAreas(in: root, maxSearchDepth: initialSearchDepth)

        // Fallback for known Electron apps if fast path didn't find WebArea
        if webAreas.isEmpty && isKnownElectron {
            webAreas = findWebAreas(in: root, maxSearchDepth: 15)
        }

        if !webAreas.isEmpty {
            // Scan web areas with reset depth (they contain the actual clickable content)
            for webArea in webAreas {
                scanRecursively(
                    element: webArea,
                    into: &results,
                    depth: 0,
                    maxDepth: maxDepth,
                    isWebContent: true,
                    screenFrame: screenFrame
                )
            }
            // Also scan non-web parts of the window (toolbars, etc.) but shallow
            scanRecursively(
                element: root,
                into: &results,
                depth: 0,
                maxDepth: min(maxDepth, 10),
                skipWebAreas: true,
                screenFrame: screenFrame
            )
        } else {
            // Normal app - scan from root (no container-depth-skip)
            scanRecursively(element: root, into: &results, depth: 0, maxDepth: maxDepth, screenFrame: screenFrame)
        }

        return results
    }

    /// Fast search for AXWebArea elements (Electron/Chromium web content containers)
    private func findWebAreas(in element: AXUIElement, maxSearchDepth: Int, currentDepth: Int = 0) -> [AXUIElement] {
        guard currentDepth < maxSearchDepth else {
            return []
        }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRole, &roleRef)
        let role = roleRef as? String ?? ""

        // Found a web area - return it (don't recurse into it here)
        if role == "AXWebArea" {
            return [element]
        }

        // Recurse into children
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else {
            return []
        }

        var webAreas: [AXUIElement] = []
        for child in children {
            webAreas.append(contentsOf: findWebAreas(
                in: child,
                maxSearchDepth: maxSearchDepth,
                currentDepth: currentDepth + 1
            ))
        }
        return webAreas
    }

    /// Core recursive scanner — uses AXUIElementCopyMultipleAttributeValues to batch
    /// 6 attributes into 1 Mach IPC roundtrip instead of 6+ sequential calls.
    /// Each AXUIElementCopyAttributeValue is ~0.3-1ms IPC. For 1000 nodes × 6 calls = ~3-6s.
    /// Batched: 1000 nodes × 1 call = ~0.3-1s.
    ///
    /// `clipRect` narrows as we recurse into scroll containers. Children outside the
    /// current clip rect are skipped entirely — this avoids fetching attributes for
    /// hundreds of off-viewport rows in Xcode's file navigator, outline views, etc.
    private func scanRecursively(
        element: AXUIElement,
        into results: inout [HintableElement],
        depth: Int,
        maxDepth: Int,
        skipWebAreas: Bool = false,
        isWebContent: Bool = false,
        screenFrame: CGRect,
        clipRect: CGRect? = nil
    ) {
        guard results.count < maxElements else {
            return
        }
        guard depth < maxDepth else {
            return
        }

        let visibleRect = clipRect ?? screenFrame

        // ── Batch AX fetch: 1 IPC call for 6 attributes ──
        // Indices: [0]=role [1]=subrole [2]=position [3]=size [4]=hidden [5]=children
        var rawValues: CFArray?
        AXUIElementCopyMultipleAttributeValues(
            element,
            [
                kAXRoleAttribute,
                kAXSubroleAttribute,
                kAXPositionAttribute,
                kAXSizeAttribute,
                "AXHidden",
                kAXChildrenAttribute,
            ] as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0),
            &rawValues
        )
        guard let rawValues else {
            return
        }
        let values = rawValues as NSArray
        guard values.count == 6 else {
            return
        }

        // [0] Role — required, check first (cheapest reject before frame extraction)
        guard let role = values[0] as? String else {
            return
        }
        if ignoreRoles.contains(role) {
            return
        }
        if skipWebAreas && role == "AXWebArea" {
            return
        }

        // [2,3] Frame from position + size (extracted from batch, no extra IPC)
        guard let posObj = values[2] as? AnyObject,
              CFGetTypeID(posObj) == AXValueGetTypeID(),
              let sizeObj = values[3] as? AnyObject,
              CFGetTypeID(sizeObj) == AXValueGetTypeID()
        else {
            return
        }

        var posVal = CGPoint.zero
        var sizeVal = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(posObj as! AXValue, .cgPoint, &posVal)
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeObj as! AXValue, .cgSize, &sizeVal)
        let frame = CGRect(origin: posVal, size: sizeVal)

        // Visibility: skip tiny elements and elements outside the current clip rect.
        // clipRect is narrowed at each scroll container, so this catches:
        // 1. Off-screen elements (initial clipRect = screenFrame)
        // 2. Scrolled-out-of-view elements (clipRect = scroll area bounds)
        guard frame.width > 2, frame.height > 2, frame.intersects(visibleRect) else {
            return
        }

        // [4] Hidden check
        if let hidden = values[4] as? Bool, hidden {
            return
        }

        // [1] Subrole
        let subrole = values[1] as? String ?? ""

        // Clickability (may need 1 extra IPC for actions on non-obvious elements)
        let isClickable = isElementClickable(element: element, role: role, subrole: subrole) ||
            isElementClickableByHeuristics(element: element, role: role, frame: frame)

        if isClickable, role != "AXWindow", role != "AXScrollArea" {
            let description = getEnhancedDescription(element: element, role: role)
            let isText = textRoles.contains(role) || (description != nil && description!.count >= 2)

            results.append(HintableElement(
                elementRef: AXElementRef(element),
                frame: frame,
                hint: "",
                description: description,
                displayText: description,
                isTextElement: isText,
                role: role
            ))
        }

        // [5] Recurse into children (already fetched in batch)
        if !stopRecursionRoles.contains(role), let children = values[5] as? [AXUIElement] {
            let isContainerRole = isWebContent && (role == "AXGroup" || role == "AXGenericElement")
            let nextDepth = isContainerRole ? depth : depth + 1

            // Viewport-aware: narrow clip rect at scroll containers.
            // AXScrollArea/AXList/AXOutline/AXTable frame = visible viewport.
            // Children outside this rect are scrolled out of view.
            // For Xcode file navigator (500+ rows, ~30 visible) this skips ~470 subtrees.
            let childClipRect: CGRect? =
                if scrollContainerRoles.contains(role) {
                    visibleRect.intersection(frame)
                } else {
                    clipRect
                }

            let limit = min(children.count, maxChildrenPerNode)
            for i in 0..<limit {
                guard results.count < maxElements else {
                    break
                }
                scanRecursively(
                    element: children[i],
                    into: &results,
                    depth: nextDepth,
                    maxDepth: maxDepth,
                    skipWebAreas: skipWebAreas,
                    isWebContent: isWebContent,
                    screenFrame: screenFrame,
                    clipRect: childClipRect
                )
            }
        }
    }

    // MARK: - Helper Logic

    private func isElementClickable(element: AXUIElement, role: String, subrole: String) -> Bool {
        // Fast path: role-only check (no IPC needed)
        if alwaysClickableRoles.contains(role) {
            return true
        }

        // Standard Window Buttons
        if subrole == "AXCloseButton" || subrole == "AXMinimizeButton" || subrole ==
            "AXFullScreenButton" {
            return true
        }

        // Slow path: need actions check (1 IPC call)
        var actionsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXActions, &actionsRef)
        let actionNames = actionsRef as? [String] ?? []

        let hasClickableAction = !actionNames.isEmpty && actionNames.contains(where: { clickableActions.contains($0) })

        if webContentRoles.contains(role) && hasClickableAction {
            return true
        }

        // Fallback: Any element with AXPress is clickable
        if actionNames.contains("AXPress") {
            return true
        }

        return false
    }

    /// Heuristic-based clickability detection for apps with poor AX implementation (Obsidian, etc.)
    /// Optimized: frame check first (free), then minimal AX calls with early returns
    private func isElementClickableByHeuristics(element: AXUIElement, role: String, frame: CGRect) -> Bool {
        guard settings.experimentalHeuristicsEnabled else {
            return false
        }

        // 1. Frame check FIRST (no AX call) - most elements will fail here
        let isButtonSized = frame.width >= 16 && frame.width <= 400 &&
            frame.height >= 16 && frame.height <= 60

        // Relaxed size for nav items (sidebar items, tree items can be taller)
        let isNavItemSized = frame.width >= 40 && frame.width <= 800 &&
            frame.height >= 20 && frame.height <= 120

        // Skip if not appropriately sized (unless static text which can be any size)
        guard isButtonSized || isNavItemSized || role == "AXStaticText" else {
            return false
        }

        // 2. For button-sized groups/images, check focusable (single AX call)
        if isButtonSized && (role == "AXGroup" || role == "AXImage") {
            var focusableRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, "AXFocusable" as CFString, &focusableRef) == .success,
               (focusableRef as? Bool) == true {
                return true
            }
        }

        // 3. Check DOM classes for clickable patterns (Electron apps)
        if role == "AXStaticText" || role == "AXGroup" || role == "AXGenericElement" {
            if hasClickableDOMClass(element) {
                return true
            }
        }

        // 4. Parent check: if this is text/image, check if parent has clickable DOM classes
        if role == "AXStaticText" || role == "AXImage" {
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parentRef) == .success,
               let parent = parentRef {
                // swiftlint:disable:next force_cast
                if hasClickableDOMClass(parent as! AXUIElement) {
                    return true
                }
            }
        }

        return false
    }

    /// Check if element has clickable-indicating DOM classes
    private func hasClickableDOMClass(_ element: AXUIElement) -> Bool {
        var domClassRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXDOMClassList" as CFString, &domClassRef) == .success,
              let domClasses = domClassRef as? [String]
        else {
            return false
        }

        for cls in domClasses {
            let lowercased = cls.lowercased()
            // Original patterns
            if lowercased.hasPrefix("btn") || lowercased.contains("button") ||
                lowercased.contains("click") || lowercased.contains("link") ||
                lowercased.contains("tab") || lowercased.contains("action") {
                return true
            }
            // Extended patterns for Electron apps
            if lowercased.contains("tappable") || lowercased.contains("interactive") ||
                lowercased.contains("selectable") || lowercased.contains("pressable") ||
                lowercased.contains("toggle") || lowercased.contains("expand") ||
                lowercased.contains("collapse") || lowercased.contains("menu-item") ||
                lowercased.contains("nav-item") || lowercased.contains("list-item") ||
                lowercased.contains("tree-item") || lowercased.contains("is-active") ||
                lowercased.contains("is-clickable") {
                return true
            }
        }
        return false
    }

    /// Enhanced description extraction - optimized for speed
    /// Only does essential AX calls, returns early on first good result
    private func getEnhancedDescription(element: AXUIElement, role: String) -> String? {
        // Batch fetch the most important attributes in one conceptual pass
        // Priority 1: AXDescription (aria-label) - most valuable for Electron
        var descRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &descRef) == .success,
           let desc = descRef as? String, !desc.isEmpty {
            return desc
        }

        // Priority 2: AXTitle - standard label
        var titleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success,
           let title = titleRef as? String, !title.isEmpty {
            return title
        }

        // Priority 3: AXValue - for text elements (skip if role is container-like)
        if role != "AXGroup" && role != "AXGenericElement" {
            var valueRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
               let value = valueRef as? String, !value.isEmpty, value.count < 40 {
                return value
            }
        }

        // Priority 4: Child text (Electron nested structures like Obsidian tree-items)
        if let childText = extractTextFromChildren(element: element) {
            return childText
        }

        // Skip expensive DOM attribute lookups and role description
        // Just return nil - the element will still work, just without a nice label
        return nil
    }

    /// Extract text from child elements (max 3 levels deep)
    /// Handles Electron apps where clickable container has text in nested children
    private func extractTextFromChildren(
        element: AXUIElement,
        maxDepth: Int = 3,
        currentDepth: Int = 0
    )
        -> String? {
        guard currentDepth < maxDepth else {
            return nil
        }

        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRole, &roleRef)
            let role = roleRef as? String ?? ""

            // AXStaticText → get Value
            if role == "AXStaticText" {
                var valueRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXValueAttribute as CFString, &valueRef) == .success,
                   let text = valueRef as? String,
                   !text.isEmpty, text.count >= 2, text.count < 100 {
                    return text
                }
            }

            // Recurse only into containers
            if role == "AXGroup" || role == "AXGenericElement" {
                if let found = extractTextFromChildren(
                    element: child,
                    maxDepth: maxDepth,
                    currentDepth: currentDepth + 1
                ) {
                    return found
                }
            }
        }
        return nil
    }

    private func postProcess(elements: [HintableElement]) -> [HintableElement] {
        // 1. Pre-compute quality scores (NO AX calls here - description already extracted)
        struct ScoredElement {
            let element: HintableElement
            let hasGoodDesc: Bool
            let area: CGFloat
        }

        let scored = elements.map { el -> ScoredElement in
            let hasGoodDesc = el.description != nil && el.description!.count >= 3
            let area = el.frame.width * el.frame.height
            return ScoredElement(element: el, hasGoodDesc: hasGoodDesc, area: area)
        }

        // 2. Sort: good descriptions first, then smaller elements
        let sorted = scored.sorted { a, b in
            if a.hasGoodDesc != b.hasGoodDesc {
                return a.hasGoodDesc
            }
            return a.area < b.area
        }

        // 3. Spatial hash deduplication - O(n) instead of O(n²)
        // Grid cell size of 15px - elements in same/adjacent cells are potential duplicates
        let cellSize: CGFloat = 15
        var grid: [Int: Int] = [:] // grid key -> index in unique array
        var unique: [HintableElement] = []

        func gridKey(for point: CGPoint) -> Int {
            let x = Int(point.x / cellSize)
            let y = Int(point.y / cellSize)
            return x &* 73_856_093 ^ y &* 19_349_663 // Spatial hash
        }

        for scored in sorted {
            let el = scored.element
            let key = gridKey(for: el.centerPoint)

            // Check this cell and adjacent cells
            var isDuplicate = false
            for dx in -1...1 {
                for dy in -1...1 {
                    let neighborKey = key &+ dx &* 73_856_093 &+ dy &* 19_349_663
                    if let existingIdx = grid[neighborKey] {
                        let existing = unique[existingIdx]
                        // Quick center distance check
                        let dist = abs(existing.frame.midX - el.frame.midX) +
                            abs(existing.frame.midY - el.frame.midY)
                        if dist < 15 {
                            isDuplicate = true
                            // Replace if new one has better description
                            if scored.hasGoodDesc && (existing.description == nil || existing.description!.count < 3) {
                                unique[existingIdx] = el
                            }
                            break
                        }
                    }
                }
                if isDuplicate {
                    break
                }
            }

            if !isDuplicate {
                grid[key] = unique.count
                unique.append(el)
            }
        }

        // 4. Generate hints
        let hints = generateHints(count: unique.count)
        return zip(unique, hints).map { el, hint in
            var newEl = el
            newEl.hint = hint
            return newEl
        }
    }

    private func getFrame(of element: AXUIElement) -> CGRect? {
        var posVal: CGPoint = .zero
        var sizeVal: CGSize = .zero

        // Try AXFrame first (some Chromium elements use this)
        var frameRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXFrame" as CFString, &frameRef) == .success,
           let frameRef, CFGetTypeID(frameRef) == AXValueGetTypeID() {
            var rect: CGRect = .zero
            // swiftlint:disable:next force_cast
            if AXValueGetValue(frameRef as! AXValue, .cgRect, &rect) {
                return rect
            }
        }

        // Fallback to AXPosition + AXSize
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?

        AXUIElementCopyAttributeValue(element, kAXPosition, &posRef)
        AXUIElementCopyAttributeValue(element, kAXSize, &sizeRef)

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

    private func isOnScreen(_ frame: CGRect) -> Bool {
        ScreenGeometry.intersectsAnyScreen(frame)
    }

    /// Enables accessibility for Electron/Chromium apps and browsers.
    /// - Electron/Chromium: AXManualAccessibility (builds AX tree)
    /// - Firefox/Safari: AXEnhancedUserInterface (exposes web content)
    /// See: https://www.electronjs.org/docs/latest/tutorial/accessibility
    private func enableAccessibilityForElectronIfNeeded(app: NSRunningApplication, element: AXUIElement) {
        let pid = app.processIdentifier

        // Skip if already tried for this process
        guard !Self.enabledApps.contains(pid) else {
            return
        }

        // Check if Electron support is enabled in settings
        guard settings.electronAccessibilityEnabled else {
            return
        }

        // Mark as tried (regardless of outcome)
        Self.enabledApps.insert(pid)
        let bundleID = app.bundleIdentifier ?? "unknown"

        // AXManualAccessibility — Electron/Chromium apps
        let manualResult = AXUIElementSetAttributeValue(
            element,
            "AXManualAccessibility" as CFString,
            true as CFTypeRef
        )
        if manualResult == .success {
            logDebug(.accessibility, "AXManualAccessibility set for \(bundleID)")
        }

        // AXEnhancedUserInterface — Firefox, Safari, and other browsers
        let enhancedResult = AXUIElementSetAttributeValue(
            element,
            "AXEnhancedUserInterface" as CFString,
            true as CFTypeRef
        )
        if enhancedResult == .success {
            logDebug(.accessibility, "AXEnhancedUserInterface set for \(bundleID)")
        }
    }

    private func generateHints(count: Int) -> [String] {
        let userChars = settings.hintCharacters
        logDebug(.accessibility, "Hint chars: \(userChars)")
        let baseChars = Array(userChars.isEmpty ? "asdfghjkl" : userChars.lowercased())
        // Das wird verwendet, um zu verhindern, dass bspw nur A angezeigt wird, wenn es auch af label gibt. So kann man
        // das label a nicht klicken.
        let countForHints = baseChars.count

        // Wenn count <= L -> Länge 1
        // Wenn count <= L * L -> Länge 2
        // Wenn count <= L * L * L -> Länge 3
        let neccessaryLetters =
            if count > (countForHints * countForHints) {
                3
            } else if count > countForHints {
                2
            } else {
                1
            }
        logDebug(.accessibility, "Neccessary characters: \(neccessaryLetters)")

        var hints: [String] = []

        if neccessaryLetters == 1 {
            for c in baseChars {
                hints.append(String(c))
                if hints.count >= count {
                    return hints
                }
            }
        } else if neccessaryLetters == 2 {
            for c1 in baseChars {
                for c2 in baseChars {
                    hints.append("\(c1)\(c2)")
                    if hints.count >= count {
                        return hints
                    }
                }
            }
        } else {
            // Für extrem viele Elemente (n=3)
            for c1 in baseChars {
                for c2 in baseChars {
                    for c3 in baseChars {
                        hints.append("\(c1)\(c2)\(c3)")
                        if hints.count >= count {
                            return hints
                        }
                    }
                }
            }
        }

        return hints
    }
}

extension AXUIElement {
    /// Best label for display (title preferred, then description, then help, then value)
    /// Extended for Chromium/Electron apps which often use AXValue for text content
    nonisolated func bestLabel() -> String? {
        if let title = getString(kAXTitleAttribute) {
            return title
        }
        if let desc = getString(kAXDescriptionAttribute) {
            return desc
        }
        if let help = getString(kAXHelpAttribute) {
            return help
        }
        // Chromium/Electron fallbacks
        if let value = getString(kAXValueAttribute) {
            return value
        }
        return nil
    }

    /// Best description (description preferred, then title, then help, then value)
    /// Extended for Chromium/Electron apps which often use AXValue for text content
    nonisolated func bestDescription() -> String? {
        if let desc = getString(kAXDescriptionAttribute) {
            return desc
        }
        if let title = getString(kAXTitleAttribute) {
            return title
        }
        if let help = getString(kAXHelpAttribute) {
            return help
        }
        // Chromium/Electron fallbacks
        if let value = getString(kAXValueAttribute) {
            return value
        }
        if let roleDesc = getString("AXRoleDescription") {
            return roleDesc
        }
        return nil
    }

    private nonisolated func getString(_ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else {
            return nil
        }
        guard let str = value as? String, !str.isEmpty else {
            return nil
        }
        return str
    }

    @discardableResult
    nonisolated func perform(action: CFString) -> Bool {
        let result = AXUIElementPerformAction(self, action)
        return result == .success
    }

    /// Der Allzweck-Klick (Buttons, Menü-Einträge, Links)
    @discardableResult
    nonisolated func press() -> Bool {
        perform(action: kAXPressAction as CFString)
    }

    /// Kontextmenü anzeigen (Rechtsklick)
    @discardableResult
    nonisolated func showMenu() -> Bool {
        perform(action: kAXShowMenuAction as CFString)
    }
}
