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

        // Enable accessibility for Electron/Chromium apps (they disable it by default)
        // This sets AXManualAccessibility which triggers Electron to build its AX tree
        // See: https://www.electronjs.org/docs/latest/tutorial/accessibility
        enableAccessibilityForElectronIfNeeded(app: frontApp, element: appElement)

        // 1. Fenster holen
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXWindows, &windowsRef)

        guard let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            // Fallback: Wenn keine Windows API unterstützt wird, scannen wir Root synchron (selten)
            return await scanTree(root: appElement)
        }

        // 2. Parallelisierung: Jedes Fenster in einem eigenen Task scannen
        return await withTaskGroup(of: [HintableElement].self) { group in
            for window in windows {
                group.addTask {
                    await self.scanTree(root: window)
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

    // MARK: - Private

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

    /// Diese Rollen betrachten wir als "Leaf Nodes". Wir schauen NICHT in sie hinein.
    /// Das spart massiv Zeit (z.B. Text in Buttons ignorieren).
    /// Note: We DO recurse into AXOutlineRow, AXTreeItem, AXListItem because Electron
    /// apps often nest clickable elements inside these containers.
    private let stopRecursionRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
    ]

    private func scanTree(root: AXUIElement) async -> [HintableElement] {
        var results: [HintableElement] = []
        let maxDepth = settings.hintScanningDepth

        // Optimization: Find AXWebArea elements and scan them with reset depth
        // This skips Electron/Chromium wrapper layers (~10 levels) and starts fresh at web content
        let webAreas = findWebAreas(in: root, maxSearchDepth: 15)

        if !webAreas.isEmpty {
            // Scan web areas with reset depth (they contain the actual clickable content)
            for webArea in webAreas {
                scanRecursively(element: webArea, into: &results, depth: 0, maxDepth: maxDepth)
            }
            // Also scan non-web parts of the window (toolbars, etc.) but shallow
            scanRecursively(element: root, into: &results, depth: 0, maxDepth: min(maxDepth, 10), skipWebAreas: true)
        } else {
            // Normal app - scan from root
            scanRecursively(element: root, into: &results, depth: 0, maxDepth: maxDepth)
        }

        return results
    }

    /// Fast search for AXWebArea elements (Electron/Chromium web content containers)
    private func findWebAreas(in element: AXUIElement, maxSearchDepth: Int, currentDepth: Int = 0) -> [AXUIElement] {
        guard currentDepth < maxSearchDepth else { return [] }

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
        guard let children = childrenRef as? [AXUIElement] else { return [] }

        var webAreas: [AXUIElement] = []
        for child in children {
            webAreas.append(contentsOf: findWebAreas(in: child, maxSearchDepth: maxSearchDepth, currentDepth: currentDepth + 1))
        }
        return webAreas
    }

    private func scanRecursively(
        element: AXUIElement,
        into results: inout [HintableElement],
        depth: Int,
        maxDepth: Int,
        skipWebAreas: Bool = false
    ) {
        // Hard Limit für Tiefe
        guard depth < maxDepth else {
            return
        }

        // 1. Attribute Batch-Abruf (Optimierung ist in C-API schwer, wir machen Einzelabrufe effizient)

        // Frame Check ZUERST! Wenn es off-screen ist, brauchen wir Attribute gar nicht prüfen.
        // Das ist die wichtigste Performance-Optimierung.
        guard let frame = getFrame(of: element) else {
            return
        }

        // Nur weitermachen, wenn sichtbar (und nicht winzig)
        // TODO: Für pallette müssen wir das flaggable machen
        if !isOnScreen(frame) {
            return
        }

        // Hidden Check
        // TODO: Für pallette müssen wir das flaggable machen
        var hiddenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXHidden, &hiddenRef)
        if let hidden = hiddenRef as? Bool, hidden == true {
            return
        }

        // Rollen holen
        var roleRef: CFTypeRef?
        var subroleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRole, &roleRef)
        AXUIElementCopyAttributeValue(element, kAXSubrole, &subroleRef)

        let role = roleRef as? String ?? ""
        let subrole = subroleRef as? String ?? ""

        // Skip AXWebArea if we're scanning non-web parts (they're scanned separately with reset depth)
        if skipWebAreas && role == "AXWebArea" {
            return
        }

        // IGNORE - Skip roles that are never interesting
        let ignoreRoles: Set<String> = [
            "AXScrollBar",      // Scrollbars
            "AXSplitter",       // Splitter handles
            "AXGrowArea",       // Window resize area
            "AXRuler",          // Rulers
            "AXValueIndicator", // Slider indicators
            "AXMatte",          // Background mattes
            "AXLayoutArea",     // Layout containers
            "AXLayoutItem",     // Layout items
        ]
        if ignoreRoles.contains(role) {
            return
        }

        // 2. Ist es klickbar?
        let isClickable = isElementClickable(element: element, role: role, subrole: subrole)

        if isClickable {
            // Wir fügen es hinzu. Da wir später deduplizieren, ist es okay wenn Container auch dabei sind.
            // Aber: ScrollAreas/Windows selbst wollen wir selten klicken.
            if role != "AXWindow", role != "AXScrollArea" {
                let description = element.bestDescription()
                results.append(HintableElement(element: element, frame: frame, hint: "", description: description))
            }
        }

        // 3. Rekursion (Stop bei Leaf Nodes)
        if !stopRecursionRoles.contains(role) {
            var childrenRef: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)

            if let children = childrenRef as? [AXUIElement] {
                // Smart depth: Don't count pure container roles (AXGroup, AXGenericElement)
                // These are just wrappers in Electron/web apps and inflate depth artificially
                // This allows depth=15 to reach much deeper into the actual UI structure
                let isContainerRole = role == "AXGroup" || role == "AXGenericElement"
                let nextDepth = isContainerRole ? depth : depth + 1

                for child in children {
                    scanRecursively(element: child, into: &results, depth: nextDepth, maxDepth: maxDepth, skipWebAreas: skipWebAreas)
                }
            }
        }
    }

    // MARK: - Helper Logic

    private func isElementClickable(element: AXUIElement, role: String, subrole: String) -> Bool {
        let alwaysClickableRoles: Set<String> = [
            "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
            "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
            "AXMenuItem", "AXTabButton",
            // Electron/Chromium tree and list items
            "AXOutlineRow", "AXTreeItem", "AXListItem",
            // Additional Chromium/web roles
            "AXTab", "AXTabGroup", "AXDisclosureTriangle",
            "AXComboBox", "AXIncrementor", "AXColorWell",
        ]

        if alwaysClickableRoles.contains(role) {
            return true
        }

        // Standard Window Buttons
        if subrole == "AXCloseButton" || subrole == "AXMinimizeButton" || subrole ==
            "AXFullScreenButton" {
            return true
        }

        // Get available actions for this element
        var actionsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXActions, &actionsRef)
        let actionNames = actionsRef as? [String] ?? []

        // Clickable actions - check for any of these
        let clickableActions: Set<String> = [
            "AXPress", "AXShowMenu", "AXPick", "AXConfirm",
            "AXOpen", "AXCancel", "AXRaise", "AXShowAlternateUI",
        ]
        let hasClickableAction = !actionNames.isEmpty && actionNames.contains(where: { clickableActions.contains($0) })

        // Chromium/Electron web content roles - check for clickable action
        let webContentRoles: Set<String> = [
            "AXGroup", "AXImage", "AXStaticText",
            "AXCell", "AXRow", // List/tree items in VSCode
            "AXHeading", "AXParagraph", // Web content elements
            "AXGenericElement", // Catch-all for web elements
            "AXWebArea", // Web view container (for tabs)
            "AXOutline", "AXList", "AXTree", // Container types that might be clickable
        ]

        if webContentRoles.contains(role) && hasClickableAction {
            return true
        }

        // Fallback: Any element with AXPress is clickable
        if actionNames.contains("AXPress") {
            return true
        }

        return false
    }

    private func postProcess(elements: [HintableElement]) -> [HintableElement] {
        // 1. Deduplizierung (Spatial De-duping)
        // Wenn zwei Elemente fast den gleichen Frame haben, nimm das kleinere (wahrscheinlich das Kind/Button)
        // oder wenn identisch, bevorzuge bestimmte Rollen.
        // Vereinfacht: Wir entfernen Elemente, die andere Elemente komplett umschließen und fast gleich groß sind.

        let sorted = elements.sorted { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
        var unique: [HintableElement] = []

        for element in sorted {
            // Prüfe ob dieses Element schon von einem bereits hinzugefügten (kleineren) Element "abgedeckt" wird
            // (Center distance < X)
            let isDuplicate = unique.contains { existing in
                abs(existing.frame.midX - element.frame.midX) < 5 &&
                    abs(existing.frame.midY - element.frame.midY) < 5 &&
                    abs(existing.frame.width - element.frame.width) < 5 &&
                    abs(existing.frame.height - element.frame.height) < 5
            }

            if !isDuplicate {
                unique.append(element)
            }
        }

        // 2. Hints generieren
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
        guard let screen = NSScreen.main else {
            return false
        }
        // Einfacher Intersection Check ist schneller als komplette Sichtbarkeitsprüfung
        // Puffer von 2px, um 1px Linien zu ignorieren
        return frame.width > 2 && frame.height > 2 &&
            frame.intersects(screen.frame)
    }

    // MARK: - Electron/Chromium Support

    /// Cache to track which apps we've already enabled accessibility for
    /// (to avoid setting it repeatedly on every scan)
    private static var enabledApps: Set<pid_t> = []

    /// Enables accessibility for Electron/Chromium apps by setting AXManualAccessibility.
    /// We simply try this for ALL apps - if unsupported, nothing happens.
    /// See: https://www.electronjs.org/docs/latest/tutorial/accessibility
    private func enableAccessibilityForElectronIfNeeded(app: NSRunningApplication, element: AXUIElement) {
        let pid = app.processIdentifier

        // Skip if already tried for this process
        guard !Self.enabledApps.contains(pid) else { return }

        // Check if Electron support is enabled in settings
        guard settings.electronAccessibilityEnabled else { return }

        // Mark as tried (regardless of outcome)
        Self.enabledApps.insert(pid)

        // Try to set AXManualAccessibility - works for Electron, ignored by others
        let result = AXUIElementSetAttributeValue(
            element,
            "AXManualAccessibility" as CFString,
            true as CFTypeRef
        )

        // Log only on success (Electron apps)
        if result == .success || result == .attributeUnsupported {
            let bundleID = app.bundleIdentifier ?? "unknown"
            logDebug(.accessibility, "AXManualAccessibility set for \(bundleID)")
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
        return value as? String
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
