import ApplicationServices
import Cocoa

// MARK: - AXUIElement + Hint Helpers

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

    // swiftlint:disable:next modifier_order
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
