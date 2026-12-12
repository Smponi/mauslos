import Foundation

// MARK: - MenuBarCommand

/// Everything the status item menu can do. `rawValue` is the `NSMenuItem.tag`.
enum MenuBarCommand: Int, CaseIterable {
    case toggle = 1
    case grantAccess
    case retryPause
    case acknowledgeNotice
    case changeActivation
    case openSettings
    case showSetup
    case checkForUpdates
    case quit
}

// MARK: - UpdateMenuState

/// Whether the menu offers "Check for Updates…": builds without an update key do not update themselves.
enum UpdateMenuState: Equatable {
    case unavailable
    /// Disabled while a check is already running.
    case available(isEnabled: Bool)
}

// MARK: - MenuBarNote

/// A display-only explanation above the command that resolves it (missing access, failed pause, activation change).
struct MenuBarNote: Equatable {
    let symbolName: String
    /// Nil when the header's status line already says it.
    var title: String?
    let message: String
}

// MARK: - MenuBarMenuEntry

/// What the status item menu shows, as values (ADR 0012); `MenuBarMenuController` maps it to `NSMenuItem`s.
/// Everything that acts is a native item (keyboard, type-select, VoiceOver from AppKit); SwiftUI only draws the
/// display-only parts: header, notes, key caps.
enum MenuBarMenuEntry: Equatable {
    /// App icon, name and status in words (view).
    case header
    case command(title: String, command: MenuBarCommand, keyEquivalent: String = "", isEnabled: Bool = true)
    /// Explanation for the next command (view).
    case note(MenuBarNote)
    /// The bound shortcuts as key caps (view).
    case shortcuts
    /// A line of secondary text that wraps (view).
    case placeholder(String)
    case separator

    // MARK: - Internal

    var command: MenuBarCommand? {
        if case let .command(_, command, _, _) = self {
            return command
        }
        return nil
    }

    static func entries(
        status: MenuBarStatus,
        notice: ActivationChangeNotice?,
        activation: ActivationModifierSet,
        updates: UpdateMenuState = .unavailable
    )
        -> [Self] {
        var entries: [Self] = [.header]
        entries += stateEntries(for: status)
        if let notice {
            entries += [
                .separator,
                .note(MenuBarNote(
                    symbolName: "keyboard.badge.ellipsis",
                    title: notice.title,
                    message: notice.message(activation: activation)
                )),
                .command(title: String(localized: "Got It"), command: .acknowledgeNotice),
                .command(title: String(localized: "Change…"), command: .changeActivation),
            ]
        }
        entries.append(.separator)
        entries.append(status.showsSetupInsteadOfToggle
            ? .placeholder(String(localized: "Once access is granted, your shortcuts appear here."))
            : .shortcuts)
        entries += [
            .separator,
            .command(title: String(localized: "Settings…"), command: .openSettings, keyEquivalent: ","),
            .command(title: String(localized: "Setup Guide…"), command: .showSetup),
        ]
        if case let .available(isEnabled) = updates {
            entries.append(.command(
                title: String(localized: "Check for Updates…"),
                command: .checkForUpdates,
                isEnabled: isEnabled
            ))
        }
        entries += [
            .separator,
            .command(title: String(localized: "Quit Mauslos"), command: .quit, keyEquivalent: "q"),
        ]
        return entries
    }

    // MARK: - Private

    /// The pause/resume command, or — when that cannot work — what fixes it.
    private static func stateEntries(for status: MenuBarStatus) -> [Self] {
        switch status.kind {
        case .needsPermission:
            [
                .note(MenuBarNote(
                    symbolName: "lock.shield",
                    message: String(localized: "Without it, Mauslos can’t see your keys or the controls on screen.")
                )),
                .command(title: String(localized: "Grant Access…"), command: .grantAccess),
            ]
        case .failed:
            [
                .note(MenuBarNote(
                    symbolName: "exclamationmark.triangle",
                    message: String(localized: "A mouse button Mauslos was holding could not be released.")
                )),
                .command(title: String(localized: "Try Again"), command: .retryPause),
            ]
        case .active,
             .paused,
             .transitioning:
            [.command(title: status.toggleTitle, command: .toggle, isEnabled: status.isToggleEnabled)]
        }
    }
}
