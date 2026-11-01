import SwiftUI

// MARK: - OnboardingWelcomeStep

struct OnboardingWelcomeStep: View {
    var body: some View {
        VStack(spacing: 28) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)

            OnboardingStepHeader(
                symbolName: nil,
                title: "Welcome to Mouseless",
                subtitle: "Click, scroll and navigate your Mac without reaching for the mouse."
            )

            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(
                    symbolName: "character.cursor.ibeam",
                    title: "Click anything with hints",
                    detail: "Every button gets a short label. Type it to click."
                )
                FeatureRow(
                    symbolName: "square.grid.3x3",
                    title: "Jump anywhere with the grid",
                    detail: "Two keystrokes land the pointer on any spot of the screen."
                )
                FeatureRow(
                    symbolName: "scroll",
                    title: "Scroll and run menu commands",
                    detail: "Pick a scroll area or search every action of the current app."
                )
            }
            .frame(maxWidth: 440, alignment: .leading)

            Text("Setup takes about a minute.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - OnboardingDoneStep

struct OnboardingDoneStep: View {
    // MARK: - Internal

    var body: some View {
        VStack(spacing: 24) {
            OnboardingStepHeader(
                symbolName: "checkmark.seal.fill",
                title: "You're All Set",
                subtitle: LocalizedStringKey(MenuBarKeyHint.instruction(
                    activation: settings.activationModifiers,
                    tapShowsHints: settings.tapToShowHints && settings.hintModeEnabled
                ))
            )

            LazyVGrid(
                columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(MenuBarKeyHint.hints(keyLabel: settings.boundKeyLabel(for:))) { hint in
                    HStack(spacing: 10) {
                        KeyCap(label: hint.keys)
                        Text(hint.label)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(hint.label): \(hint.keys)")
                }
            }
            .frame(maxWidth: 440)

            VStack(spacing: 10) {
                Toggle("Open Mouseless at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { _, enabled in
                        LaunchAtLoginManager.setEnabled(enabled)
                    }
                Text("Mouseless lives in the menu bar. Change keys anytime in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled
}

// MARK: - FeatureRow

private struct FeatureRow: View {
    let symbolName: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
