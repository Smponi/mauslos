import ApplicationServices
import CoreGraphics

// MARK: - HintableElement

/// Note: Sendable to allow use from detached tasks (scanning happens off main actor)
nonisolated struct HintableElement: Identifiable, @unchecked Sendable {
    let id = UUID()

    /// Wrapper für den AXUIElement mit korrektem Memory Management.
    /// Siehe AXElementRef.swift für Details zum Problem und der Lösung.
    ///
    /// **Warum nicht direkt `let element: AXUIElement`?**
    /// AXUIElement ist ein CF-Typ. Wenn dieses Struct kopiert wird,
    /// wird der Pointer kopiert aber nicht der Reference Count erhöht.
    /// Das führt zu Double-Free Crashes wenn beide Kopien zerstört werden.
    let elementRef: AXElementRef

    let frame: CGRect
    var hint: String
    let description: String?

    // Enhanced fields for ActionMode text highlighting
    let displayText: String? // Extracted/computed text for display
    let isTextElement: Bool // true = text content, false = icon/image
    let role: String // Cached role for quick access

    /// Convenience accessor für den rohen AXUIElement.
    /// Ermöglicht weiterhin `element.press()` etc. ohne Code-Änderungen.
    var element: AXUIElement {
        elementRef.element
    }

    var centerPoint: CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Convert to lightweight cache entry (drops AXUIElement reference)
    func toCachedEntry() -> CachedHintEntry {
        CachedHintEntry(
            frame: frame,
            hint: hint,
            description: description,
            role: role.isEmpty ? element.roleString() : role
        )
    }
}

// MARK: - CachedHintEntry

/// Lightweight cache entry - stores only data needed for display
/// AXUIElement refs are resolved on-demand when user selects a hint
nonisolated struct CachedHintEntry: Identifiable {
    let id = UUID()
    let frame: CGRect
    let hint: String
    let description: String?
    let role: String // For verification during resolution

    var centerPoint: CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }
}

// MARK: - AXUIElement Role Helper

extension AXUIElement {
    nonisolated func roleString() -> String {
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(self, kAXRoleAttribute as CFString, &roleRef)
        return roleRef as? String ?? ""
    }
}
