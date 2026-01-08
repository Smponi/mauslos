import ApplicationServices
import Cocoa

// MARK: - Action Scanner

/// Concurrent scanner for all actionable elements: visible hints + menu bar
actor ActionScanner {
    private let hintScanner: ConcurrentAccessibilityScanner
    private let settings: SettingsProviding

    // Cached attribute names
    private let kAXMenuBar = kAXMenuBarAttribute as CFString
    private let kAXChildren = kAXChildrenAttribute as CFString
    private let kAXRole = kAXRoleAttribute as CFString
    private let kAXEnabled = kAXEnabledAttribute as CFString
    private let kAXTitle = kAXTitleAttribute as CFString

    // System menu items to filter (Apple menu)
    private let systemMenuTitles: Set<String> = [
        "About This Mac", "Über diesen Mac",
        "System Preferences", "System Settings", "Systemeinstellungen",
        "App Store",
        "Recent Items", "Benutzte Objekte",
        "Force Quit", "Sofort beenden",
        "Sleep", "Ruhezustand",
        "Restart", "Neustart",
        "Shut Down", "Ausschalten",
        "Lock Screen", "Bildschirm sperren",
        "Log Out", "Abmelden"
    ]

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
        self.hintScanner = ConcurrentAccessibilityScanner(settings: settings)
    }

    // MARK: - Public API

    /// Result containing both ActionItems and raw HintableElements for overlay
    struct ScanResult {
        let items: [ActionItem]
        let hintElements: [HintableElement]  // For visual overlay
    }

    /// Scan all actionable elements concurrently (hints + menus)
    /// Returns both ActionItems for the list and HintableElements for visual overlay
    func scanAllActions(includeSystemMenu: Bool) async -> ScanResult {
        // Scan hints first (we need both ActionItems and raw elements)
        let rawHints = await hintScanner.scanClickableElements()
        let hintItems = rawHints.compactMap { hint -> ActionItem? in
            let hintCode = hint.hint
            let label = hint.element.bestLabel() ?? hint.description
            guard !hintCode.isEmpty else { return nil }
            return ActionItem(
                element: hint.element,
                title: hintCode.uppercased(),
                description: label,
                breadcrumb: [],
                source: .hint,
                frame: hint.frame
            )
        }

        // Scan menus
        let menuItems = await scanMenuBar(includeSystemMenu: includeSystemMenu)

        return ScanResult(
            items: menuItems + hintItems,
            hintElements: rawHints
        )
    }

    // MARK: - Menu Bar Scanning

    /// Scan the entire menu bar of the frontmost app
    private func scanMenuBar(includeSystemMenu: Bool) async -> [ActionItem] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return [] }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

        var menuBarRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXMenuBar, &menuBarRef)
        guard result == .success, let menuBar = menuBarRef as! AXUIElement? else { return [] }

        var results: [ActionItem] = []
        scanMenuChildren(of: menuBar, breadcrumb: [], into: &results, includeSystemMenu: includeSystemMenu, isAppleMenu: false)
        return results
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
        guard let children = childrenRef as? [AXUIElement] else { return }

        for (index, child) in children.enumerated() {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRole, &roleRef)
            let role = roleRef as? String ?? ""

            let title = child.bestLabel() ?? ""
            let newBreadcrumb = breadcrumb + (title.isEmpty ? [] : [title])

            // First menu bar item (index 0) is the Apple menu
            let isThisAppleMenu = isAppleMenu || (role == "AXMenuBarItem" && index == 0 && breadcrumb.isEmpty)

            switch role {
            case "AXMenuBarItem", "AXMenu":
                // Container - recurse into children
                scanMenuChildren(of: child, breadcrumb: newBreadcrumb, into: &results, includeSystemMenu: includeSystemMenu, isAppleMenu: isThisAppleMenu)

            case "AXMenuItem":
                // Skip separators and disabled items
                guard !title.isEmpty, !isSeparator(title), !isDisabled(child) else { continue }

                // Filter system menu items if not included
                if !includeSystemMenu && isAppleMenu {
                    continue
                }

                let item = ActionItem(
                    element: child,
                    title: title,
                    description: child.bestDescription(),
                    breadcrumb: Array(breadcrumb.dropFirst()), // Drop app name from breadcrumb
                    source: .menu,
                    frame: nil
                )
                results.append(item)

                // Check for submenu
                var subChildrenRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXChildren, &subChildrenRef)
                if let subChildren = subChildrenRef as? [AXUIElement], !subChildren.isEmpty {
                    scanMenuChildren(of: child, breadcrumb: newBreadcrumb, into: &results, includeSystemMenu: includeSystemMenu, isAppleMenu: isThisAppleMenu)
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
}

// MARK: - AXUIElement Extensions

extension AXUIElement {
    /// Get the best label for display (title preferred)
    func bestLabel() -> String? {
        if let title = axStringLabel(kAXTitleAttribute) { return title }
        if let desc = axStringLabel(kAXDescriptionAttribute) { return desc }
        if let help = axStringLabel(kAXHelpAttribute) { return help }
        return nil
    }

    private func axStringLabel(_ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }
}
