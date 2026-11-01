import SwiftUI

// MARK: - OnboardingView

struct OnboardingView: View {
    // MARK: - Internal

    let model: OnboardingModel
    let permissionFlow: PermissionFlow
    let onFinish: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OnboardingProgress(current: model.step)
                .padding(.top, 32)
                .padding(.bottom, 4)

            // Fixed window size; longer translations or warnings scroll instead of clipping the footer.
            GeometryReader { proxy in
                ScrollView {
                    stepContent
                        .padding(.horizontal, 48)
                        .padding(.vertical, 20)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }

            Divider()

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .frame(width: OnboardingWindow.contentSize.width, height: OnboardingWindow.contentSize.height)
        .background(.background)
        .onChange(of: permissionFlow.stage) { _, stage in
            if stage == .ready {
                AccessibilityNotification.Announcement(String(localized: "Access granted. Mouseless is running."))
                    .post()
            }
        }
    }

    // MARK: - Private

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stepTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .opacity.combined(with: .offset(x: 24)),
                removal: .opacity.combined(with: .offset(x: -24))
            )
    }

    private var continueTitle: String {
        model.step == .welcome ? String(localized: "Get Started") : String(localized: "Continue")
    }

    private var stepContent: some View {
        ZStack {
            switch model.step {
            case .welcome:
                OnboardingWelcomeStep()
                    .transition(stepTransition)
            case .permission:
                OnboardingPermissionStep(permissionFlow: permissionFlow)
                    .transition(stepTransition)
            case .shortcut:
                OnboardingShortcutStep()
                    .transition(stepTransition)
            case .practice:
                OnboardingPracticeStep(model: model, isRunning: permissionFlow.stage == .ready)
                    .transition(stepTransition)
            case .done:
                OnboardingDoneStep()
                    .transition(stepTransition)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if model.step.previous != nil, model.step != .done {
                Button("Back") {
                    navigate(model.goBack)
                }
                .keyboardShortcut("[", modifiers: .command)
            }

            Spacer()

            if model.step == .practice, model.practiceOutcome != .success {
                Button("Skip") {
                    navigate(model.goForward)
                }
            }

            if model.step == .done {
                Button("Start Using Mouseless", action: onFinish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(continueTitle) {
                    navigate(model.goForward)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canContinue(permissionStage: permissionFlow.stage))
            }
        }
        .controlSize(.large)
    }

    private func navigate(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            action()
        }
    }
}

// MARK: - OnboardingProgress

/// Dots plus a VoiceOver-readable "Step n of m" label; current step is a wider capsule, not just a color.
private struct OnboardingProgress: View {
    let current: OnboardingStep

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases) { step in
                    Capsule()
                        .fill(step.rawValue <= current.rawValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: step == current ? 22 : 7, height: 7)
                }
            }
            Text(current.progressLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(current.progressLabel)
    }
}

// MARK: - OnboardingStepHeader

struct OnboardingStepHeader: View {
    let symbolName: String?
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    /// Working steps use a smaller header so their controls stay above the fold.
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            if let symbolName {
                Image(systemName: symbolName)
                    .font(.system(size: compact ? 30 : 40, weight: .regular))
                    .foregroundStyle(.tint)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(compact ? .title2.weight(.semibold) : .title.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(compact ? .body : .title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 520)
    }
}

// MARK: - KeyCap

/// A keyboard key drawn like a physical cap. Used in instructions and the cheat sheet.
struct KeyCap: View {
    let label: String
    /// Side word under one-sided modifiers ("right"); macOS has no glyph for the right ⌥.
    var caption: String?
    var isLit = false

    var body: some View {
        VStack(spacing: 0) {
            Text(label)
                .font(.system(.body, design: .rounded).weight(.medium))
            if let caption {
                Text(caption)
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 26)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            isLit ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.background),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .overlay(RoundedRectangle(cornerRadius: 6)
            .strokeBorder(isLit ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator)))
        .shadow(color: .primary.opacity(0.12), radius: 0, y: 1)
        .scaleEffect(isLit ? 1.06 : 1)
        .animation(.spring(duration: 0.18), value: isLit)
    }
}

// MARK: - ActivationKeyCaps

/// Key caps for the activation keys in display order, with the side caption.
struct ActivationKeyCaps: View {
    let activation: ActivationModifierSet
    var isLit = false

    var body: some View {
        ForEach(activation.displayKeys) { key in
            KeyCap(label: key.symbol, caption: activation.sideCaption, isLit: isLit)
        }
    }
}
