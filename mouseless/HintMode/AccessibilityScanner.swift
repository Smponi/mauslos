import ApplicationServices
import Cocoa

class AccessibilityScanner {
    
    // MARK: - AX Constants (nicht alle sind als Konstanten verfügbar)
    private let kAXActionsAttribute = "AXActions"
    private let kAXLinkRole = "AXLink"
    
    func scanClickableElements() -> [HintableElement] {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            print("⚠️ No frontmost application")
            return []
        }
        
        print("🔍 Scanning \(frontApp.localizedName ?? "unknown")...")
        
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var elements: [HintableElement] = []
        
        scanRecursively(element: appElement, into: &elements, depth: 0)
        
        let hints = generateHints(count: elements.count)
        
        let result = zip(elements.indices, hints).map { index, hint in
            var element = elements[index]
            element.hint = hint
            return element
        }
        
        print("🔍 Found \(result.count) clickable elements")
        return result
    }
    
    private func scanRecursively(
        element: AXUIElement,
        into results: inout [HintableElement],
        depth: Int
    ) {
        guard depth < 20 else { return }
        
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        
        let clickableRoles: Set<String> = [
            kAXButtonRole,
            kAXLinkRole,
            kAXMenuItemRole,
            kAXCheckBoxRole,
            kAXRadioButtonRole,
            kAXPopUpButtonRole,
            kAXTextFieldRole,
            kAXComboBoxRole,
            kAXTabGroupRole,
            kAXMenuButtonRole,
            kAXIncrementorRole,
            kAXCellRole,
            kAXImageRole,
            kAXStaticTextRole
        ]
        
        if let role = roleRef as? String {
            var actionsRef: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXActionsAttribute as CFString, &actionsRef)
            let hasActions = (actionsRef as? [String])?.isEmpty == false
            
            if clickableRoles.contains(role) || hasActions {
                if let frame = getFrame(of: element), isValidFrame(frame) {
                    results.append(HintableElement(element: element, frame: frame, hint: ""))
                }
            }
        }
        
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
        
        if let children = childrenRef as? [AXUIElement] {
            for child in children {
                scanRecursively(element: child, into: &results, depth: depth + 1)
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
        let chars = Array("asdfghjkl")
        var hints: [String] = []
        
        for c in chars {
            hints.append(String(c))
            if hints.count >= count { return hints }
        }
        
        for c1 in chars {
            for c2 in chars {
                hints.append("\(c1)\(c2)")
                if hints.count >= count { return hints }
            }
        }
        
        return hints
    }
    
    private func isValidFrame(_ frame: CGRect) -> Bool {
        guard frame.width > 5 && frame.height > 5 else { return false }
        guard let screen = NSScreen.main else { return false }
        
        let screenFrame = screen.frame
        return frame.minX < screenFrame.maxX &&
               frame.maxX > screenFrame.minX &&
               frame.minY < screenFrame.maxY &&
               frame.maxY > screenFrame.minY
    }
}
