import SwiftUI

// MARK: - ActivationSettingsSection

/// Settings → General → Activation: keys, side, tap-to-hint, matching policy. ADR 0008.
struct ActivationSettingsSection: View {
    // MARK: - Internal

    var body: some View {
        Section("Activation") {
            ActivationShortcutRecorder(
                title: String(localized: "Activation Keys"),
                selection: Binding(
                    get: { settings.activationModifiers },
                    set: { settings.updateActivationModifiers($0) }
                )
            )

            Picker("Side", selection: Binding(
                get: { settings.activationModifiers.side },
                set: { settings.updateActivationModifiers(settings.activationModifiers.withSide($0)) }
            )) {
                Text("Either side").tag(ModifierSide.either)
                Text("Left only").tag(ModifierSide.left)
                Text("Right only").tag(ModifierSide.right)
            }
            Text(sideExplanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Tap to show hints", isOn: $settings.tapToShowHints)
            if settings.tapToShowHints {
                LabeledContent("Tap length") {
                    HStack {
                        Slider(
                            value: $settings.activationTapThreshold,
                            in: ActivationGestureDetector.tapThresholdRange,
                            step: 0.02
                        )
                        .frame(maxWidth: 180)
                        .accessibilityLabel("Tap length")
                        Text("\(Int((settings.activationTapThreshold * 1000).rounded())) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
            Text(tapExplanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Activate even when other modifiers are held", isOn: Binding(
                get: { settings.activationMatchPolicy == .superset },
                set: { settings.activationMatchPolicy = $0 ? .superset : .exact }
            ))
            Text("""
            Expert option. When off, \(settings.activationModifiers.displaySymbols) only works on its own: \
            shortcuts that add another modifier, and characters typed with an extra ⇧, reach your apps.
            """)
            .font(.caption)
            .foregroundStyle(settings.activationMatchPolicy == .superset ? .orange : .secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared

    private var sideExplanation: String {
        switch settings.activationModifiers.side {
        case .either:
            String(localized: "Both keys of the pair activate Mouseless.")
        case .right:
            String(localized: """
            Only the key to the right of the space bar activates Mouseless; the left one keeps typing € @ and \
            accents. No right key on your keyboard? Choose "Either side" or record another combination.
            """)
        case .left:
            String(localized: "Only the left key activates Mouseless; the right one keeps typing.")
        }
    }

    private var tapExplanation: String {
        let symbols = settings.activationModifiers.displaySymbols
        if settings.tapToShowHints {
            return String(
                localized: "Tap \(symbols) alone to show hints, tap again to hide them. Hold it for commands."
            )
        }
        return String(localized: "Hold \(symbols) for commands; hints only open with their key.")
    }
}
