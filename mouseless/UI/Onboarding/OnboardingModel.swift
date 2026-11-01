import CoreGraphics
import Foundation
import Observation

// MARK: - OnboardingStep

enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome
    case permission
    case shortcut
    case practice
    case done

    // MARK: - Lifecycle

    init?(argument: String) {
        guard let step = Self.allCases.first(where: { $0.argument == argument.lowercased() }) else {
            return nil
        }
        self = step
    }

    // MARK: - Internal

    var id: Int {
        rawValue
    }

    var title: String {
        switch self {
        case .welcome:
            String(localized: "Welcome")
        case .permission:
            String(localized: "Accessibility")
        case .shortcut:
            String(localized: "Activation Keys")
        case .practice:
            String(localized: "Practice")
        case .done:
            String(localized: "Done")
        }
    }

    var progressLabel: String {
        String(localized: "Step \(rawValue + 1) of \(Self.allCases.count): \(title)")
    }

    var next: Self? {
        Self(rawValue: rawValue + 1)
    }

    var previous: Self? {
        Self(rawValue: rawValue - 1)
    }

    // MARK: - Private

    private var argument: String {
        switch self {
        case .welcome: "welcome"
        case .permission: "permission"
        case .shortcut: "shortcut"
        case .practice: "practice"
        case .done: "done"
        }
    }
}

// MARK: - OnboardingLaunchOptions

/// Launch arguments for verification and screenshots, e.g.
/// `-MouselessForceOnboarding YES -MouselessOnboardingStep practice`.
struct OnboardingLaunchOptions {
    // MARK: - Lifecycle

    init(defaults: UserDefaults) {
        forceOnboarding = defaults.bool(forKey: "MouselessForceOnboarding")
        initialStep = defaults.string(forKey: "MouselessOnboardingStep").flatMap { OnboardingStep(argument: $0) }
    }

    // MARK: - Internal

    let forceOnboarding: Bool
    let initialStep: OnboardingStep?
}

// MARK: - PracticeOutcome

enum PracticeOutcome: Equatable {
    case waiting
    case mouseClick
    case wrongTarget
    case success
}

// MARK: - PracticeEvaluator

/// Decides whether a practice-button press came from a real hint selection.
/// A hint selection posts `.hintTargetSelected` right before it synthesizes the click.
struct PracticeEvaluator {
    var hintWindow: TimeInterval = 1.5
    private(set) var lastHintSelection: Date?

    mutating func recordHintSelection(at date: Date) {
        lastHintSelection = date
    }

    mutating func evaluate(isTarget: Bool, at date: Date) -> PracticeOutcome {
        let viaHint = lastHintSelection.map { date.timeIntervalSince($0) <= hintWindow } ?? false
        lastHintSelection = nil
        guard viaHint else {
            return .mouseClick
        }
        return isTarget ? .success : .wrongTarget
    }
}

// MARK: - ShortcutChoice

/// Activation presets offered during setup (ADR 0008). Right ⌥ is recommended for everyone: with exact matching it
/// never captures typing on the left ⌥, ⌘⌥ shortcuts, window-manager ⌃⌥ combos or VoiceOver's ⌃⌥ keys.
enum ShortcutChoice: Hashable, Identifiable {
    case rightOption
    case controlShift
    case controlOption
    case eitherOption
    case custom

    // MARK: - Internal

    var id: Self {
        self
    }

    var modifiers: ActivationModifierSet? {
        switch self {
        case .rightOption: .default
        case .controlShift: ActivationModifierSet(keys: [.control, .shift])
        case .controlOption: ActivationModifierSet(keys: [.control, .option])
        case .eitherOption: .legacyDefault
        case .custom: nil
        }
    }

    static func recommended(voiceOverEnabled _: Bool) -> Self {
        .rightOption
    }

    /// With VoiceOver, ⌃⌥ (VoiceOver's own keys) is not offered as a preset; it stays reachable via Custom.
    static func choices(voiceOverEnabled: Bool) -> [Self] {
        voiceOverEnabled
            ? [.rightOption, .controlShift, .eitherOption, .custom]
            : [.rightOption, .controlShift, .controlOption, .eitherOption, .custom]
    }

    static func matching(_ modifiers: ActivationModifierSet) -> Self {
        [.rightOption, .controlShift, .controlOption, .eitherOption].first { $0.modifiers == modifiers } ?? .custom
    }
}

// MARK: - ActivationKeyProbe

/// What the setup guide's live key check shows while the user presses modifiers.
enum ActivationKeyProbe: Equatable {
    case waiting
    case recognized
    /// Right key family, wrong side (left ⌥ while right ⌥ is configured).
    case otherSide
    case otherModifiers

    // MARK: - Internal

    /// nil when no modifier is held: the view keeps the last result on screen.
    static func evaluate(rawFlags: UInt64, activation: ActivationModifierSet) -> Self? {
        let flags = CGEventFlags(rawValue: rawFlags)
        if activation.allowsEntry(flags, policy: .exact) {
            return .recognized
        }
        let held = rawFlags & ModifierFlagMask.generic
        guard held != 0 else {
            return nil
        }
        if held == activation.rawValue, activation.side != .either {
            return .otherSide
        }
        return .otherModifiers
    }
}

// MARK: - OnboardingModel

@MainActor
@Observable
final class OnboardingModel {
    // MARK: - Lifecycle

    init(step: OnboardingStep = .welcome) {
        self.step = step
    }

    // MARK: - Internal

    var step: OnboardingStep
    var practiceOutcome: PracticeOutcome = .waiting

    func canContinue(permissionStage: PermissionStage) -> Bool {
        switch step {
        case .permission:
            permissionStage == .ready
        case .practice:
            practiceOutcome == .success
        case .welcome,
             .shortcut,
             .done:
            true
        }
    }

    func goForward() {
        if let next = step.next {
            step = next
        }
    }

    func goBack() {
        if let previous = step.previous {
            step = previous
        }
    }
}
