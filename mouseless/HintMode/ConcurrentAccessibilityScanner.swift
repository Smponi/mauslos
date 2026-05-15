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

    // MARK: - Electron/Chromium Support

    /// Cache to track which apps we've already enabled accessibility for
    /// (to avoid setting it repeatedly on every scan)
    static var enabledApps: Set<pid_t> = []

    /// Injected dependency
    let settings: SettingsProviding

    // Cache für Attribut-Namen (String-Erzeugung sparen)
    let kAXRole = kAXRoleAttribute as CFString
    let kAXSubrole = kAXSubroleAttribute as CFString
    let kAXHidden = "AXHidden" as CFString
    let kAXWindows = "AXWindows" as CFString
    let kAXChildren = kAXChildrenAttribute as CFString
    let kAXPosition = kAXPositionAttribute as CFString
    let kAXSize = kAXSizeAttribute as CFString
    let kAXActions = "AXActions" as CFString

    let threshold = 5

    /// Max clickable elements to collect — bounds total work.
    /// 300 is more than enough for any screen; prevents runaway scans in heavy apps.
    let maxElements = 300

    /// Max children to scan per container node — prevents explosion in tables/outlines
    /// with hundreds of rows (Xcode file navigator, large lists, etc.)
    let maxChildrenPerNode = 50

    /// Diese Rollen betrachten wir als "Leaf Nodes". Wir schauen NICHT in sie hinein.
    /// Das spart massiv Zeit (z.B. Text in Buttons ignorieren).
    /// Note: We DO recurse into AXOutlineRow, AXTreeItem, AXListItem because Electron
    /// apps often nest clickable elements inside these containers.
    let stopRecursionRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
        "AXTextArea", // Code editors (Xcode etc.) — thousands of AXStaticText children per editor
    ]

    /// Roles to skip entirely — never contain clickable content.
    /// Instance property to avoid recreating Set on every recursive call.
    let ignoreRoles: Set = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler",
        "AXValueIndicator", "AXMatte", "AXLayoutArea", "AXLayoutItem",
    ]

    /// Roles always considered clickable (no actions IPC needed)
    let alwaysClickableRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXTextField", "AXMenuButton", "AXSlider",
        "AXMenuItem", "AXTabButton",
        "AXOutlineRow", "AXTreeItem", "AXListItem",
        "AXTab", "AXTabGroup", "AXDisclosureTriangle",
        "AXComboBox", "AXIncrementor", "AXColorWell",
    ]

    /// Actions that indicate clickability
    let clickableActions: Set = [
        "AXPress", "AXShowMenu", "AXPick", "AXConfirm",
        "AXOpen", "AXCancel", "AXRaise", "AXShowAlternateUI",
    ]

    /// Web content roles that need action check for clickability
    let webContentRoles: Set = [
        "AXGroup", "AXImage", "AXStaticText",
        "AXCell", "AXRow",
        "AXHeading", "AXParagraph",
        "AXGenericElement", "AXWebArea",
        "AXOutline", "AXList", "AXTree",
    ]

    /// Text-based roles for hint label display
    let textRoles: Set = [
        "AXStaticText", "AXLink", "AXButton", "AXMenuItem",
        "AXOutlineRow", "AXTreeItem", "AXListItem", "AXCell",
    ]

    /// Scroll container roles whose frame defines a viewport clip rect.
    /// Children outside this rect are scrolled out of view → skip entire subtrees.
    let scrollContainerRoles: Set = [
        "AXScrollArea", "AXList", "AXOutline", "AXTable",
    ]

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
}
