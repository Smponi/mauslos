import AppKit
import SwiftUI

// MARK: - OnboardingShortcutStep

struct OnboardingShortcutStep: View {
    // MARK: - Internal

    var body: some View {
        VStack(spacing: 24) {
            OnboardingStepHeader(
                symbolName: "keyboard",
                title: "Choose Your Activation Keys",
                subtitle: """
                Hold these keys to take control. While they're held, letter keys move, click and show hints \
                instead of typing.
                """,
                compact: true
            )

            VStack(alignment: .leading, spacing: 14) {
                ForEach(choices) { choice in
                    ChoiceRow(
                        choice: choice,
                        isRecommended: choice == recommended,
                        isSelected: selectedChoice == choice
                    ) {
                        select(choice)
                    }
                }

                if selectedChoice == .custom {
                    ActivationShortcutRecorder(
                        title: String(localized: "Custom Shortcut"),
                        selection: Binding(
                            get: { settings.activationModifiers },
                            set: { settings.updateActivationModifiers($0) }
                        )
                    )
                    .padding(.leading, 30)
                }
            }
            .frame(maxWidth: 460, alignment: .leading)

            Label {
                Text("""
                Option alone is also how you type characters like €, @ or accents. A two-key combination \
                keeps typing unaffected.
                """)
            } icon: {
                Image(systemName: "info.circle")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 460, alignment: .leading)
        }
        .onAppear(perform: applyRecommendationOnFirstRun)
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @State private var customSelected = false

    private var voiceOverEnabled: Bool {
        NSWorkspace.shared.isVoiceOverEnabled
    }

    private var recommended: ShortcutChoice {
        ShortcutChoice.recommended(voiceOverEnabled: voiceOverEnabled)
    }

    private var choices: [ShortcutChoice] {
        ShortcutChoice.choices(voiceOverEnabled: voiceOverEnabled)
    }

    private var selectedChoice: ShortcutChoice {
        customSelected ? .custom : ShortcutChoice.matching(settings.activationModifiers)
    }

    private func select(_ choice: ShortcutChoice) {
        customSelected = choice == .custom
        if let modifiers = choice.modifiers {
            settings.updateActivationModifiers(modifiers)
        }
    }

    /// Fresh installs start on ⌥ (shared default); suggest a combination that never collides with typing.
    private func applyRecommendationOnFirstRun() {
        guard !settings.onboardingCompleted, settings.activationModifiers == .default else {
            return
        }
        select(recommended)
    }
}

// MARK: - ChoiceRow

/// Radio-style row: native radio semantics for VoiceOver, key caps for sighted users.
private struct ChoiceRow: View {
    // MARK: - Internal

    let choice: ShortcutChoice
    let isRecommended: Bool
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        if let modifiers = choice.modifiers {
                            ForEach(modifiers.displayKeys) { key in
                                KeyCap(label: key.symbol)
                            }
                        }
                        Text(title)
                            .font(.headline)
                        if isRecommended {
                            Text("Recommended")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.tint.opacity(0.15), in: Capsule())
                        }
                    }
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Private

    private var title: String {
        switch choice {
        case .controlOption: String(localized: "Control + Option")
        case .controlShift: String(localized: "Control + Shift")
        case .optionOnly: String(localized: "Option only")
        case .custom: String(localized: "Custom…")
        }
    }

    private var detail: String {
        switch choice {
        case .controlOption:
            String(localized: "Comfortable to hold and never types a character.")
        case .controlShift:
            String(localized: "Leaves the VoiceOver keys (Control + Option) free.")
        case .optionOnly:
            String(localized: "Fastest, but blocks Option characters like € and @ while held.")
        case .custom:
            String(localized: "Record any combination of up to three modifier keys.")
        }
    }
}
