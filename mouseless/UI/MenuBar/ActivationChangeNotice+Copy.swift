import Foundation

// MARK: - ActivationChangeNotice + Copy

extension ActivationChangeNotice {
    var title: String {
        String(localized: "Activation keys changed")
    }

    func message(activation: ActivationModifierSet) -> String {
        let symbols = activation.displaySymbols
        switch self {
        case .movedToRightOption:
            return String(localized: """
            Mouseless now listens to \(symbols) only. The left ⌥ types €, @ and accents again, and shortcuts like \
            ⌘⌥I always reach your apps. Tap \(symbols) to show hints.
            """)
        case .exactMatching:
            return String(localized: """
            \(symbols) now only activates Mouseless on its own: shortcuts that add another modifier reach your \
            apps. Tap \(symbols) to show hints.
            """)
        }
    }

    /// Short form for the one-time launch HUD.
    func hudDetail(activation: ActivationModifierSet) -> String {
        switch self {
        case .movedToRightOption:
            String(localized: "Now \(activation.displaySymbols) only. Details in the menu bar.")
        case .exactMatching:
            String(localized: "Other modifiers no longer trigger Mouseless. Details in the menu bar.")
        }
    }
}

extension ActivationChangeNotice {
    /// One-time, non-modal launch HUD after settings migration v2; the menu bar menu carries the details until
    /// dismissed.
    /// `nil` means the shared instances; they are resolved in the body because default-argument expressions are
    /// nonisolated in Swift 5 mode and cannot touch MainActor singletons.
    static func announceOnceIfPending(
        settings: UserSettings? = nil,
        defaults: UserDefaults = .mouseless,
        presenter: FeedbackHUD? = nil
    ) {
        let settings = settings ?? .shared
        let presenter = presenter ?? .shared
        guard let notice = settings.pendingActivationChangeNotice,
              !defaults.bool(forKey: SettingsMigration.Key.activationChangeAnnounced)
        else {
            return
        }
        defaults.set(true, forKey: SettingsMigration.Key.activationChangeAnnounced)
        presenter.present(
            UserFeedback(
                symbolName: "keyboard.badge.ellipsis",
                title: notice.title,
                detail: notice.hudDetail(activation: settings.activationModifiers)
            ),
            duration: .seconds(6)
        )
    }
}
