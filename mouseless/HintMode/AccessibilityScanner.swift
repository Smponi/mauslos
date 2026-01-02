import ApplicationServices
import Cocoa

class AccessibilityScanner {
    private let settings: SettingsProviding
    private let kAXActionsAttribute = "AXActions"

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
    }
    
    func scanClickableElements() -> [HintableElement] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return [] }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        
        var elements: [HintableElement] = []
        
        // Strategie: Wir holen uns explizit die Fenster der App, statt alles zu scannen
        // Das vermeidet oft die Menüleiste.
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, "AXWindows" as CFString, &windowsRef)
        
        if let windows = windowsRef as? [AXUIElement] {
            for window in windows {
                scanRecursively(element: window, into: &elements, depth: 0)
            }
        } else {
            // Fallback: Wenn keine Windows-Liste da ist (selten), scanne alles, aber filtere Menü
            scanRecursively(element: appElement, into: &elements, depth: 0)
        }
        
        let hints = generateHints(count: elements.count)
        
        return zip(elements.indices, hints).map { index, hint in
            var element = elements[index]
            element.hint = hint
            return element
        }
    }
    
    private func scanRecursively(element: AXUIElement, into results: inout [HintableElement], depth: Int) {
        guard depth < 20 else { return }
        
        // 1. Role & Subrole & Hidden Check
        var roleRef: CFTypeRef?
        var subroleRef: CFTypeRef?
        var hiddenRef: CFTypeRef?
        
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
        AXUIElementCopyAttributeValue(element, "AXHidden" as CFString, &hiddenRef) // String literal
        
        // Wenn versteckt, sofort abbrechen (auch keine Kinder scannen)
        if let hidden = hiddenRef as? Bool, hidden == true {
            return
        }
        
        let role = roleRef as? String ?? ""
        let subrole = subroleRef as? String ?? ""
        
        // IGNORE LIST
        if role == "AXMenuBar" { return }
        
        // 2. Clickable Check
        let interestingRoles: Set<String> = [
            "AXButton", "AXLink", "AXMenuItem", "AXCheckBox",
            "AXRadioButton", "AXPopUpButton", "AXTextField",
            "AXComboBox", "AXTabGroup", "AXMenuButton", "AXCell",
            "AXStaticText", "AXImage"
        ]
        
        var actionsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXActionsAttribute as CFString, &actionsRef)
        let actionNames = actionsRef as? [String] ?? []
        let hasPressAction = actionNames.contains("AXPress") || actionNames.contains("AXShowMenu")
        
        let isClickableRole = interestingRoles.contains(role)
        let isStandardWindowButton = subrole == "AXCloseButton" || subrole == "AXMinimizeButton" || subrole == "AXFullScreenButton"
        
        if (isClickableRole || hasPressAction || isStandardWindowButton) {
            if let frame = getFrame(of: element), isValidFrame(frame) {
                // Keine Fenster selbst als Hint markieren, nur deren Inhalt
                if role != "AXWindow" && role != "AXScrollArea" {
                    results.append(HintableElement(element: element, frame: frame, hint: ""))
                }
            }
        }
        
        // 3. Rekursion
        if role != "AXStaticText" {
            var childrenRef: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
            
            if let children = childrenRef as? [AXUIElement] {
                for child in children {
                    scanRecursively(element: child, into: &results, depth: depth + 1)
                }
            }
        }
    }
    
    private func getFrame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)
        
        guard let positionValue = positionRef,
              let sizeValue = sizeRef,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else { return nil }
        
        var position = CGPoint.zero
        var size = CGSize.zero
        
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        
        return CGRect(origin: position, size: size)
    }
    
    private func generateHints(count: Int) -> [String] {
        let userChars = settings.hintCharacters
        logDebug(.accessibility, "Hint chars: \(userChars)")
        let baseChars = Array(userChars.isEmpty ? "asdfghjkl" : userChars.lowercased())
        
        var hints: [String] = []
        
        // 1. Runde: Einzelne Zeichen
        for c in baseChars {
            hints.append(String(c))
            if hints.count >= count { return hints }
        }
        
        // 2. Runde: Kombinationen (aa, as, ad...)
        for c1 in baseChars {
            for c2 in baseChars {
                hints.append("\(c1)\(c2)")
                if hints.count >= count { return hints }
            }
        }
        
        return hints
    }
    
    private func isValidFrame(_ frame: CGRect) -> Bool {
        guard frame.width > 0 && frame.height > 0 else { return false }
        guard let screen = NSScreen.main else { return false }
        
        // Muss auf dem Bildschirm sichtbar sein
        let intersection = screen.frame.intersection(frame)
        return !intersection.isNull && intersection.width > 2 && intersection.height > 2
    }
}
