import Foundation

// MARK: - ActivationModifierSet + Display

extension ActivationModifierSet {
    /// Keys in Apple's canonical shortcut order: ⌃ ⌥ ⇧ ⌘.
    var displayKeys: [ModifierKey] {
        let order: [ModifierKey] = [.control, .option, .shift, .command]
        return order.filter(keys.contains)
    }

    /// "⌃ ⌥", or "Right ⌥" for a one-sided activation (macOS has no separate glyph for the right-hand keys).
    var displaySymbols: String {
        let symbols = displayKeys.map(\.symbol).joined(separator: " ")
        switch side {
        case .either:
            return symbols
        case .left:
            return String(localized: "Left \(symbols)")
        case .right:
            return String(localized: "Right \(symbols)")
        }
    }

    /// Short side word for key-cap captions; nil when either side counts.
    var sideCaption: String? {
        switch side {
        case .either: nil
        case .left: String(localized: "left")
        case .right: String(localized: "right")
        }
    }
}
