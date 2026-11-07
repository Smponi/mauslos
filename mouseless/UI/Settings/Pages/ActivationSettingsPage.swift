import SwiftUI

// MARK: - ActivationSettingsPage

/// Activation keys, side, tap-to-hint, matching policy (ADR 0008).
struct ActivationSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.activation) {
            Section {
                ActivationShortcutRecorder(
                    title: SettingID.activationKeys.title,
                    selection: $store.activationModifiers
                )
                .setting(.activationKeys)

                Picker(selection: Binding(
                    get: { store.activationModifiers.side },
                    set: { store.activationModifiers = store.activationModifiers.withSide($0) }
                )) {
                    Text("Either Side").tag(ModifierSide.either)
                    Text("Left Only").tag(ModifierSide.left)
                    Text("Right Only").tag(ModifierSide.right)
                } label: {
                    Text(SettingID.activationSide.title)
                    Text(sideExplanation)
                }
                .setting(.activationSide)
            }

            Section {
                Toggle(isOn: $store.tapToShowHints) {
                    Text(SettingID.tapToShowHints.title)
                    Text(tapExplanation)
                }
                .setting(.tapToShowHints)

                if store.tapToShowHints {
                    LabeledContent {
                        HStack {
                            Slider(
                                value: $store.activationTapThreshold,
                                in: ActivationGestureDetector.tapThresholdRange,
                                step: 0.02
                            ) {
                                Text(SettingID.tapLength.title)
                            }
                            .labelsHidden()
                            .frame(minWidth: 140, maxWidth: 220)
                            ValueLabel(text: milliseconds)
                        }
                    } label: {
                        Text(SettingID.tapLength.title)
                        Text("A press shorter than this counts as a tap.")
                    }
                    .setting(.tapLength)
                    .accessibilityValue(milliseconds)
                }
            } header: {
                Text("Tapping")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { store.activationMatchPolicy == .superset },
                    set: { store.activationMatchPolicy = $0 ? .superset : .exact }
                )) {
                    Text(SettingID.matchPolicy.title)
                    Text(matchPolicyExplanation)
                }
                .setting(.matchPolicy)
            } header: {
                Text("Expert")
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store

    private var milliseconds: String {
        String(localized: "\(Int((store.activationTapThreshold * 1000).rounded())) ms")
    }

    private var sideExplanation: String {
        switch store.activationModifiers.side {
        case .either:
            String(localized: "Both keys of the pair activate Mouseless.")
        case .right:
            String(localized: """
            Only the key to the right of the space bar activates Mouseless; the left one keeps typing € @ and \
            accents. No right key on your keyboard? Choose “Either Side” or record another combination.
            """)
        case .left:
            String(localized: "Only the left key activates Mouseless; the right one keeps typing.")
        }
    }

    private var tapExplanation: String {
        let symbols = store.activationModifiers.displaySymbols
        if store.tapToShowHints {
            return String(
                localized: "Tap \(symbols) alone to show hints, tap again to hide them. Hold it for commands."
            )
        }
        return String(localized: "Hold \(symbols) for commands; hints only open with their key.")
    }

    private var matchPolicyExplanation: String {
        let symbols = store.activationModifiers.displaySymbols
        if store.activationMatchPolicy == .superset {
            return String(localized: """
            On: \(symbols) also activates while ⌘, ⌃ or another modifier is held — those shortcuts no longer \
            reach your apps.
            """)
        }
        return String(localized: """
        Off: \(symbols) only works on its own. Shortcuts that add another modifier, and characters typed with an \
        extra ⇧, reach your apps.
        """)
    }
}
