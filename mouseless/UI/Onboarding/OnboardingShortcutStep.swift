import AppKit
import SwiftUI

// MARK: - OnboardingShortcutStep

struct OnboardingShortcutStep: View {
    // MARK: - Internal

    var body: some View {
        // Scrolls only when the custom recorder is open and the step outgrows the window.
        ScrollView {
            content
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
            applyRecommendationOnFirstRun()
            startProbe()
        }
        .onDisappear(perform: stopProbe)
        .onChange(of: settings.activationModifiers) { _, _ in
            probe = .waiting
        }
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @State private var customSelected = false
    @State private var probe = ActivationKeyProbe.waiting
    @State private var probeMonitor: Any?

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

    private var content: some View {
        VStack(spacing: 14) {
            OnboardingStepHeader(
                symbolName: nil,
                title: "Choose Your Activation Key",
                subtitle: """
                Tap it to show hints. Hold it and letter keys move, click and scroll instead of typing.
                """,
                compact: true
            )

            ActivationPreview(activation: settings.activationModifiers, probe: probe)
                .frame(maxWidth: 460)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(choices) { choice in
                    ChoiceRow(
                        choice: choice,
                        isRecommended: choice == recommended,
                        isSelected: selectedChoice == choice,
                        voiceOverEnabled: voiceOverEnabled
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
        }
        .frame(maxWidth: .infinity)
    }

    private func select(_ choice: ShortcutChoice) {
        customSelected = choice == .custom
        if let modifiers = choice.modifiers {
            settings.updateActivationModifiers(modifiers)
        }
    }

    /// Installs that ran an older build may still hold plain ⌥ before the guide finishes; suggest right ⌥.
    private func applyRecommendationOnFirstRun() {
        guard !settings.onboardingCompleted, settings.activationModifiers == .legacyDefault else {
            return
        }
        select(recommended)
    }

    /// Local monitor only: sees modifier presses while the setup window is key. The release keeps the last result.
    private func startProbe() {
        stopProbe()
        probeMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            if let result = ActivationKeyProbe.evaluate(
                rawFlags: UInt64(event.modifierFlags.rawValue),
                activation: settings.activationModifiers
            ) {
                probe = result
            }
            return event
        }
    }

    private func stopProbe() {
        if let probeMonitor {
            NSEvent.removeMonitor(probeMonitor)
        }
        probeMonitor = nil
    }
}

// MARK: - ActivationPreview

/// Live "Tap X / Hold X" card. The key caps light up when the configured key is recognized; pressing the other side
/// explains the difference, and a fallback hint covers keyboards without that key.
private struct ActivationPreview: View {
    // MARK: - Internal

    let activation: ActivationModifierSet
    let probe: ActivationKeyProbe

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(verb: String(localized: "Tap"), result: String(localized: "show hints, tap again to hide"))
            row(verb: String(localized: "Hold"), result: holdResult)
            Label(probeText, systemImage: probeSymbol)
                .font(.callout)
                .foregroundStyle(probe == .recognized ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.15), value: probe)
                .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared

    private var holdResult: String {
        let movement = [MouseAction.moveUp, .moveLeft, .moveDown, .moveRight]
            .compactMap { settings.boundKeyLabel(for: $0) }
            .joined(separator: " ")
        guard !movement.isEmpty, let click = settings.boundKeyLabel(for: .click) else {
            return String(localized: "use your Mouseless keys")
        }
        return String(localized: "+ \(movement) move, \(click) clicks")
    }

    private var probeText: String {
        let symbols = activation.displaySymbols
        switch probe {
        case .waiting:
            return String(localized: "Press \(symbols) now to check it.")
        case .recognized:
            return String(localized: "\(symbols) recognized.")
        case .otherSide:
            return activation.side == .right
                ? String(localized: "That's the left one. Use the key to the right of the space bar.")
                : String(localized: "That's the right one. Use the key to the left of the space bar.")
        case .otherModifiers:
            return String(localized: "Press only \(symbols), no other modifier.")
        }
    }

    private var probeSymbol: String {
        switch probe {
        case .waiting: "hand.point.up.left"
        case .recognized: "checkmark.circle.fill"
        case .otherSide: "arrow.left.and.right"
        case .otherModifiers: "exclamationmark.circle"
        }
    }

    private func row(verb: String, result: String) -> some View {
        HStack(spacing: 8) {
            Text(verb)
                .font(.headline)
                .fixedSize()
                .frame(minWidth: 52, alignment: .leading)
            ActivationKeyCaps(activation: activation, isLit: probe == .recognized)
            Text(result)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(verb) \(activation.descriptiveLabel): \(result)")
    }
}

// MARK: - ChoiceRow

/// Radio-style row: native radio semantics for VoiceOver, key caps for sighted users.
private struct ChoiceRow: View {
    // MARK: - Internal

    let choice: ShortcutChoice
    let isRecommended: Bool
    let isSelected: Bool
    let voiceOverEnabled: Bool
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
                            ActivationKeyCaps(activation: modifiers)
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
                        .fixedSize(horizontal: false, vertical: true)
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
        case .rightOption: String(localized: "Right Option")
        case .controlShift: String(localized: "Control + Shift")
        case .controlOption: String(localized: "Control + Option")
        case .eitherOption: String(localized: "Either Option key")
        case .custom: String(localized: "Custom…")
        }
    }

    private var detail: String {
        switch choice {
        case .rightOption where voiceOverEnabled:
            String(localized: "The left ⌥ keeps typing. VoiceOver keeps Control + Option.")
        case .rightOption:
            String(localized: "The left ⌥ keeps typing € @ and accents. No right ⌥? Pick Control + Shift.")
        case .controlShift:
            String(localized: "Two keys, never types a character.")
        case .controlOption:
            String(localized: "Takes ⌃⌥ letter shortcuts from Rectangle, Magnet and VoiceOver.")
        case .eitherOption:
            String(localized: "Blocks Option characters like € and @ while held.")
        case .custom:
            String(localized: "Record any combination of up to three modifier keys.")
        }
    }
}
