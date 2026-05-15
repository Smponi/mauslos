import ApplicationServices
import Cocoa

// MARK: - ConcurrentAccessibilityScanner + Clickability

extension ConcurrentAccessibilityScanner {
    // MARK: - Helper Logic

    func isElementClickable(element: AXUIElement, role: String, subrole: String) -> Bool {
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

        let hasClickableAction = !actionNames.isEmpty && actionNames.contains { clickableActions.contains($0) }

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
    func isElementClickableByHeuristics(element: AXUIElement, role: String, frame: CGRect) -> Bool {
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
    func hasClickableDOMClass(_ element: AXUIElement) -> Bool {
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
    func getEnhancedDescription(element: AXUIElement, role: String) -> String? {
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
    func extractTextFromChildren(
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
}
