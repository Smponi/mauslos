import SwiftUI

// MARK: - OnboardingPracticeStep

/// Practice surface: the user performs a real hint click on a target button. The hint path is confirmed through
/// `.hintTargetSelected`, so a plain mouse click is recognized and gently redirected.
struct OnboardingPracticeStep: View {
    // MARK: - Internal

    static let completedAtKey = "onboardingPracticeCompletedAt"

    let model: OnboardingModel
    let isRunning: Bool

    var body: some View {
        VStack(spacing: 22) {
            OnboardingStepHeader(
                symbolName: nil,
                title: "Try It: Click with a Hint",
                subtitle: "Press “Click Me” without touching the mouse.",
                compact: true
            )

            instructions

            practiceSurface

            outcomeMessage
                .frame(minHeight: 44)
        }
        .onReceive(NotificationCenter.default.publisher(for: .hintTargetSelected)) { _ in
            evaluator.recordHintSelection(at: Date())
        }
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @State private var evaluator = PracticeEvaluator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hintKey: String? {
        settings.boundKeyLabel(for: .hintMode)
    }

    private var tapShowsHints: Bool {
        settings.tapToShowHints && settings.hintModeEnabled
    }

    @ViewBuilder private var instructions: some View {
        let activation = settings.activationModifiers
        if tapShowsHints {
            HStack(spacing: 14) {
                InstructionStep(number: 1, text: "Tap") {
                    ActivationKeyCaps(activation: activation)
                }
                InstructionStep(number: 2, text: "Type the label on “Click Me”") {
                    EmptyView()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(
                localized: "Tap \(activation.descriptiveLabel), then type the label shown on Click Me."
            ))
        } else if let hintKey {
            HStack(spacing: 14) {
                InstructionStep(number: 1, text: "Hold") {
                    ActivationKeyCaps(activation: activation)
                }
                InstructionStep(number: 2, text: "Press") {
                    KeyCap(label: hintKey)
                }
                InstructionStep(number: 3, text: "Type the label on “Click Me”") {
                    EmptyView()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(
                localized: """
                Hold \(activation.descriptiveLabel), press \(hintKey), \
                then type the label shown on Click Me.
                """
            ))
        } else {
            Text("Hint mode has no key yet. Assign one in Settings › Controls, then come back.")
                .foregroundStyle(.secondary)
        }
    }

    private var practiceSurface: some View {
        HStack(spacing: 18) {
            Button("Not this one") { press(isTarget: false) }
            Button("Click Me") { press(isTarget: true) }
                .buttonStyle(.borderedProminent)
                .accessibilityHint("Practice target. Select it with a hint.")
            Button("Nor this one") { press(isTarget: false) }
        }
        .controlSize(.extraLarge)
        .padding(.horizontal, 36)
        .padding(.vertical, 28)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .disabled(!isRunning || model.practiceOutcome == .success)
    }

    @ViewBuilder private var outcomeMessage: some View {
        if !isRunning {
            Label("Mouseless isn't running yet. Go back and allow Accessibility access.", systemImage: "lock")
                .foregroundStyle(.secondary)
        } else {
            switch model.practiceOutcome {
            case .waiting:
                Text("Waiting for your hint click…")
                    .foregroundStyle(.secondary)
            case .mouseClick:
                Label("That was the mouse. Try it with the keys above.", systemImage: "computermouse")
                    .foregroundStyle(.secondary)
            case .wrongTarget:
                Label("Close! That was another button. Look for the label on “Click Me”.", systemImage: "scope")
                    .foregroundStyle(.secondary)
            case .success:
                Label("Nice — that was a real hint click.", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.tint)
                    .symbolEffect(.bounce, value: reduceMotion ? false : model.practiceOutcome == .success)
            }
        }
    }

    private func press(isTarget: Bool) {
        let outcome = evaluator.evaluate(isTarget: isTarget, at: Date())
        withAnimation(reduceMotion ? nil : .snappy) {
            model.practiceOutcome = outcome
        }
        switch outcome {
        case .success:
            UserDefaults.mouseless.set(Date(), forKey: Self.completedAtKey)
            AccessibilityNotification.Announcement(String(localized: "Nice — that was a real hint click.")).post()
        case .mouseClick:
            AccessibilityNotification.Announcement(String(localized: "That was the mouse. Try it with the keys."))
                .post()
        case .wrongTarget:
            AccessibilityNotification.Announcement(String(localized: "That was another button. Try again.")).post()
        case .waiting:
            break
        }
    }
}

// MARK: - InstructionStep

private struct InstructionStep<Keys: View>: View {
    let number: Int
    let text: LocalizedStringKey
    @ViewBuilder let keys: Keys

    var body: some View {
        HStack(spacing: 6) {
            Text(number, format: .number)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.secondary)
            Text(text)
            keys
        }
    }
}
