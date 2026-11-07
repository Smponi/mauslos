import Foundation

// MARK: - MenuBarStatus

/// Value model for the status item and popover header. Status is always symbol + text, never color alone.
struct MenuBarStatus: Equatable {
    // MARK: - Lifecycle

    init(runtimeState: MouselessRuntimeState, needsPermission: Bool) {
        switch runtimeState {
        case .running:
            kind = .active
        case .starting,
             .stopping:
            kind = .transitioning(starting: runtimeState == .starting)
        case .failed:
            kind = .failed
        case .disabled:
            kind = needsPermission ? .needsPermission : .paused
        }
    }

    // MARK: - Internal

    enum Kind: Equatable {
        case active
        case paused
        case transitioning(starting: Bool)
        case needsPermission
        case failed
    }

    /// Semantic role of the status symbol; the view maps it to a system color. Never the only signal.
    enum Tone: Equatable {
        case positive
        case neutral
        case warning
        case critical
    }

    let kind: Kind

    /// Template symbol for the menu bar button.
    var symbolName: String {
        switch kind {
        case .active,
             .transitioning:
            "cursorarrow.motionlines"
        case .paused:
            "cursorarrow.slash"
        case .needsPermission,
             .failed:
            "exclamationmark.triangle"
        }
    }

    /// Symbol shown next to the status text inside the popover.
    var badgeSymbolName: String {
        switch kind {
        case .active:
            "checkmark.circle.fill"
        case .paused:
            "pause.circle.fill"
        case .transitioning:
            "ellipsis.circle.fill"
        case .needsPermission:
            "lock.circle.fill"
        case .failed:
            "exclamationmark.triangle.fill"
        }
    }

    var title: String {
        switch kind {
        case .active:
            String(localized: "Active")
        case .paused:
            String(localized: "Paused")
        case .transitioning(starting: true):
            String(localized: "Starting…")
        case .transitioning(starting: false):
            String(localized: "Pausing…")
        case .needsPermission:
            String(localized: "Needs Accessibility Access")
        case .failed:
            String(localized: "Couldn’t Pause")
        }
    }

    /// Position of the on/off switch. A failed stop still holds resources, so it reads "on" until a retry succeeds.
    var isSwitchOn: Bool {
        switch kind {
        case .active,
             .failed: true
        case let .transitioning(starting: starting): starting
        case .paused,
             .needsPermission: false
        }
    }

    /// Accessibility value of the switch row: "On", "Off", or the transition in words.
    var switchValue: String {
        if case .transitioning = kind {
            return title
        }
        return isSwitchOn ? String(localized: "On") : String(localized: "Off")
    }

    var tone: Tone {
        switch kind {
        case .active: .positive
        case .paused,
             .transitioning: .neutral
        case .needsPermission: .warning
        case .failed: .critical
        }
    }

    var accessibilityLabel: String {
        String(localized: "Mouseless — \(title)")
    }

    var toggleTitle: String {
        switch kind {
        case .active:
            String(localized: "Pause")
        case .failed:
            String(localized: "Retry Pause")
        case .needsPermission:
            String(localized: "Set Up…")
        case .paused,
             .transitioning:
            String(localized: "Resume")
        }
    }

    var isToggleEnabled: Bool {
        if case .transitioning = kind {
            return false
        }
        return true
    }

    var showsSetupInsteadOfToggle: Bool {
        kind == .needsPermission
    }
}

// MARK: - MenuBarKeyHint

struct MenuBarKeyHint: Equatable, Identifiable {
    // MARK: - Lifecycle

    init(caps: [String], label: String) {
        keyCaps = caps
        keys = caps.joined(separator: " ")
        self.label = label
    }

    // MARK: - Internal

    /// One label per physical key, for key caps.
    let keyCaps: [String]
    /// The caps joined by spaces ("Y U I O"), for single-cap layouts and VoiceOver.
    let keys: String
    let label: String

    var id: String {
        label
    }

    /// "Tap Right ⌥ for hints. Hold it and press:" — the line above the key grid.
    static func instruction(activation: ActivationModifierSet, tapShowsHints: Bool) -> String {
        let symbols = activation.displaySymbols
        if tapShowsHints {
            return String(localized: "Tap \(symbols) for hints. Hold it and press:")
        }
        return String(localized: "Hold \(symbols) and press:")
    }

    /// Only actions with a binding appear; a "?" placeholder is never shown.
    static func hints(keyLabel: (MouseAction) -> String?) -> [Self] {
        var result: [Self] = []
        let movement = [MouseAction.moveLeft, .moveDown, .moveUp, .moveRight].compactMap(keyLabel)
        if !movement.isEmpty {
            result.append(Self(caps: movement, label: String(localized: "Move")))
        }
        let singles: [(MouseAction, String)] = [
            (.click, String(localized: "Click")),
            (.rightClick, String(localized: "Right Click")),
            (.doubleClick, String(localized: "Double Click")),
            (.hintMode, String(localized: "Hints")),
            (.gridMode, String(localized: "Grid")),
            (.scrollMode, String(localized: "Scroll Target")),
            (.actionMode, String(localized: "Actions")),
        ]
        for (action, label) in singles {
            if let keys = keyLabel(action) {
                result.append(Self(caps: [keys], label: label))
            }
        }
        return result
    }
}
