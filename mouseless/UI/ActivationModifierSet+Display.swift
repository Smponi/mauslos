import Foundation

// MARK: - ActivationModifierSet + Display

extension ActivationModifierSet {
    /// Keys in Apple's canonical shortcut order: ⌃ ⌥ ⇧ ⌘.
    var displayKeys: [ModifierKey] {
        let order: [ModifierKey] = [.control, .option, .shift, .command]
        return order.filter(keys.contains)
    }

    var displaySymbols: String {
        displayKeys.map(\.symbol).joined(separator: " ")
    }
}
