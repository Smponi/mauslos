import SwiftUI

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
    /// One-time, non-modal launch HUD after settings migration v2; the menu bar card carries the details until
    /// dismissed.
    static func announceOnceIfPending(
        settings: UserSettings = .shared,
        defaults: UserDefaults = .mouseless,
        presenter: FeedbackHUD = .shared
    ) {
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

// MARK: - ActivationChangeNoticeView

/// Non-modal "what changed" card at the top of the menu bar popover, until the user dismisses it.
struct ActivationChangeNoticeView: View {
    let notice: ActivationChangeNotice
    let activation: ActivationModifierSet
    let onDismiss: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(notice.title, systemImage: "keyboard.badge.ellipsis")
                .font(.callout.weight(.semibold))
            Text(notice.message(activation: activation))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Got It", action: onDismiss)
                    .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Change…", action: onOpenSettings)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
