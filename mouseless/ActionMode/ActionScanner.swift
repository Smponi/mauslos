import ApplicationServices
import Cocoa

// MARK: - Action Scanner

/// Concurrent scanner for all actionable elements: visible hints + menu bar
actor ActionScanner {
    // MARK: - Lifecycle

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
        hintScanner = ConcurrentAccessibilityScanner(settings: settings)
    }

    // MARK: - Internal

    /// Result containing both ActionItems and raw HintableElements for overlay
    struct ScanResult {
        let items: [ActionItem]
        let hintElements: [HintableElement] // For visual overlay
    }

    /// Scan all actionable elements concurrently (hints + menus)
    /// Returns both ActionItems for the list and HintableElements for visual overlay
    func scanAllActions(includeSystemMenu: Bool, includeMenuBar: Bool) async -> ScanResult {
        // Scan hints first (we need both ActionItems and raw elements)
        let rawHints = await hintScanner.scanClickableElements()
        let hintItems = rawHints.compactMap { hint -> ActionItem? in
            let hintCode = hint.hint
            let label = hint.displayText ?? hint.description ?? hint.element.bestLabel()
            guard !hintCode.isEmpty else {
                return nil
            }
            // Use hint.elementRef directly — already an AXElementRef from HintableElement. No re-wrapping needed.
            return ActionItem(
                elementRef: hint.elementRef,
                title: hintCode.uppercased(),
                description: label,
                breadcrumb: [],
                source: .hint,
                frame: hint.frame,
                shortcut: nil,
                displayText: label,
                isTextElement: hint.isTextElement
            )
        }

        // Scan menus (only if enabled)
        let menuItems: [ActionItem]
        if includeMenuBar {
            menuItems = await scanMenuBar(includeSystemMenu: includeSystemMenu)
        } else {
            menuItems = []
        }

        // Combine and deduplicate
        let combined = menuItems + hintItems
        let deduplicated = deduplicateItems(combined)

        return ScanResult(
            items: deduplicated,
            hintElements: rawHints
        )
    }

    // MARK: - Deduplication

    /// Key for deduplication grouping
    private struct DedupeKey: Hashable {
        let text: String
        let source: ActionSource
    }

    /// Semantic deduplication: same text + same source + near position = duplicate
    /// - Same text + different source = both kept (menu vs UI button)
    /// - Same text + far apart (>100px) = both kept (different UI elements)
    /// Optimized: O(n) using dictionary grouping instead of O(n²)
    private func deduplicateItems(_ items: [ActionItem]) -> [ActionItem] {
        let proximityThreshold: CGFloat = 100

        // Group by (normalizedText, source) for O(1) lookup
        var groups: [DedupeKey: [ActionItem]] = [:]

        for item in items {
            let key = DedupeKey(
                text: (item.displayText ?? item.title).lowercased(),
                source: item.source
            )

            if var existing = groups[key] {
                // Check if near any existing item with same key
                let isNearExisting = existing.contains { other in
                    guard let itemFrame = item.frame, let otherFrame = other.frame else {
                        // Menu items without frames: same text + same source = duplicate
                        return item.source == .menu
                    }
                    let dx = abs(itemFrame.midX - otherFrame.midX)
                    let dy = abs(itemFrame.midY - otherFrame.midY)
                    return dx < proximityThreshold && dy < proximityThreshold
                }

                if !isNearExisting {
                    existing.append(item)
                    groups[key] = existing
                }
            } else {
                groups[key] = [item]
            }
        }

        // Flatten groups back to array
        return groups.values.flatMap { $0 }
    }

    // MARK: - Private

    /// Menu cache for performance (per app, 5 second TTL, max 10 apps)
    private struct MenuCache {
        let items: [ActionItem]
        let timestamp: Date
        let includeSystemMenu: Bool
    }

    private let hintScanner: ConcurrentAccessibilityScanner
    private let settings: SettingsProviding

    private var menuCache: [String: MenuCache] = [:]
    private let cacheTTL: TimeInterval = 5.0
    private let maxCacheEntries = 10

    // Cached attribute names
    private let kAXMenuBar = kAXMenuBarAttribute as CFString
    private let kAXChildren = kAXChildrenAttribute as CFString
    private let kAXRole = kAXRoleAttribute as CFString
    private let kAXEnabled = kAXEnabledAttribute as CFString
    private let kAXTitle = kAXTitleAttribute as CFString

    // MARK: - Menu Bar Scanning

    /// Scan the entire menu bar of the frontmost app (with caching)
    private func scanMenuBar(includeSystemMenu: Bool) async -> [ActionItem] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier
        else {
            return []
        }

        // Check cache
        if let cached = menuCache[bundleID],
           cached.includeSystemMenu == includeSystemMenu,
           Date().timeIntervalSince(cached.timestamp) < cacheTTL {
            return cached.items
        }

        // Scan fresh
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

        var menuBarRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXMenuBar, &menuBarRef)
        guard result == .success, let menuBarRef else {
            return []
        }
        // CF types cannot use conditional cast (as?) — Swift compiler rejects it as "always succeeds".
        // AX API guarantees kAXMenuBarAttribute returns AXUIElement, so force cast is safe here.
        // swiftlint:disable:next force_cast
        let menuBar = menuBarRef as! AXUIElement

        var results: [ActionItem] = []
        scanMenuChildren(
            of: menuBar,
            breadcrumb: [],
            into: &results,
            includeSystemMenu: includeSystemMenu,
            isAppleMenu: false
        )

        // Update cache with eviction
        menuCache[bundleID] = MenuCache(items: results, timestamp: Date(), includeSystemMenu: includeSystemMenu)
        evictOldCacheEntries()

        return results
    }

    /// Evict oldest entries when cache exceeds limit
    private func evictOldCacheEntries() {
        guard menuCache.count > maxCacheEntries else {
            return
        }
        let sorted = menuCache.sorted { $0.value.timestamp < $1.value.timestamp }
        let toRemove = sorted.prefix(menuCache.count - maxCacheEntries)
        for (key, _) in toRemove {
            menuCache.removeValue(forKey: key)
        }
    }

    /// Recursively scan menu children
    private func scanMenuChildren(
        of element: AXUIElement,
        breadcrumb: [String],
        into results: inout [ActionItem],
        includeSystemMenu: Bool,
        isAppleMenu: Bool
    ) {
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else {
            return
        }

        for (index, child) in children.enumerated() {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRole, &roleRef)
            let role = roleRef as? String ?? ""

            let title = child.bestLabel() ?? ""
            let newBreadcrumb = breadcrumb + (title.isEmpty ? [] : [title])

            // First menu bar item (index 0) is the Apple menu
            let isThisAppleMenu = isAppleMenu || (role == "AXMenuBarItem" && index == 0 && breadcrumb.isEmpty)

            switch role {
            case "AXMenuBarItem",
                 "AXMenu":
                // Container - recurse into children
                scanMenuChildren(
                    of: child,
                    breadcrumb: newBreadcrumb,
                    into: &results,
                    includeSystemMenu: includeSystemMenu,
                    isAppleMenu: isThisAppleMenu
                )

            case "AXMenuItem":
                // Skip separators and disabled items
                guard !title.isEmpty, !isSeparator(title), !isDisabled(child) else {
                    continue
                }

                // Filter system menu items if not included
                if !includeSystemMenu && isAppleMenu {
                    continue
                }

                // Wrap AXUIElement in AXElementRef for correct memory management.
                // Menu items are stored/filtered in arrays (many struct copies) → without wrapper: double-free.
                let item = ActionItem(
                    elementRef: AXElementRef(child),
                    title: title,
                    description: child.bestDescription(),
                    breadcrumb: breadcrumb, // Full path: Editor > SwiftFormat
                    source: .menu,
                    frame: nil,
                    shortcut: getMenuShortcut(child),
                    displayText: title,
                    isTextElement: true  // Menu items always have text
                )
                results.append(item)

                // Check for submenu
                var subChildrenRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXChildren, &subChildrenRef)
                if let subChildren = subChildrenRef as? [AXUIElement], !subChildren.isEmpty {
                    scanMenuChildren(
                        of: child,
                        breadcrumb: newBreadcrumb,
                        into: &results,
                        includeSystemMenu: includeSystemMenu,
                        isAppleMenu: isThisAppleMenu
                    )
                }

            default:
                break
            }
        }
    }

    // MARK: - Helpers

    private func isDisabled(_ element: AXUIElement) -> Bool {
        var enabledRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXEnabled, &enabledRef)
        return (enabledRef as? Bool) == false
    }

    private func isSeparator(_ title: String) -> Bool {
        // Menu separators often have empty or dash-only titles
        title.trimmingCharacters(in: .whitespaces).isEmpty ||
            title.allSatisfy { $0 == "-" }
    }

    /// Extract keyboard shortcut from menu item (e.g., "⌘N")
    private func getMenuShortcut(_ element: AXUIElement) -> String? {
        // Get the command character
        var cmdCharRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXMenuItemCmdChar" as CFString, &cmdCharRef) == .success,
              let cmdChar = cmdCharRef as? String, !cmdChar.isEmpty
        else {
            return nil
        }

        // Get the modifiers (bitmask)
        var modifiersRef: CFTypeRef?
        var modifiers = 0
        if AXUIElementCopyAttributeValue(element, "AXMenuItemCmdModifiers" as CFString, &modifiersRef) == .success,
           let modValue = modifiersRef as? Int {
            modifiers = modValue
        }

        // Build shortcut string
        var shortcut = ""

        // kAXMenuItemModifierControl = 0x4
        if modifiers & 0x4 != 0 {
            shortcut += "⌃"
        }
        // kAXMenuItemModifierOption = 0x2
        if modifiers & 0x2 != 0 {
            shortcut += "⌥"
        }
        // kAXMenuItemModifierShift = 0x1
        if modifiers & 0x1 != 0 {
            shortcut += "⇧"
        }
        // Command is default (modifiers == 0 means Cmd only)
        // But if no modifiers bit set for Cmd, it's still Cmd
        // Actually: 0 = Cmd, bits are for additional modifiers
        shortcut += "⌘"

        shortcut += cmdChar.uppercased()

        return shortcut
    }
}
