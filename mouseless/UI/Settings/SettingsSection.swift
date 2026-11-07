import SwiftUI

// MARK: - SettingsSection

/// Sidebar pages, ordered by what people come to change (ADR 0012): how Mouseless starts and listens, how keys move
/// and click, then each mode, then the rarely touched rest.
enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case general
    case activation
    case keyboard
    case clicks
    case pointer
    case hints
    case grid
    case actions
    case scrolling
    case advanced
    case vim

    // MARK: - Internal

    enum Group: CaseIterable {
        case basics
        case modes
        case more

        // MARK: - Internal

        var title: String? {
            switch self {
            case .basics: nil
            case .modes: String(localized: "Modes")
            case .more: String(localized: "More")
            }
        }

        var sections: [SettingsSection] {
            SettingsSection.allCases.filter { $0.group == self }
        }
    }

    var id: String {
        rawValue
    }

    var group: Group {
        switch self {
        case .general,
             .activation,
             .keyboard,
             .clicks,
             .pointer: .basics
        case .hints,
             .grid,
             .actions,
             .scrolling: .modes
        case .advanced,
             .vim: .more
        }
    }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .activation: String(localized: "Activation")
        case .keyboard: String(localized: "Keys")
        case .clicks: String(localized: "Clicks")
        case .pointer: String(localized: "Pointer")
        case .hints: String(localized: "Hints")
        case .grid: String(localized: "Grid")
        case .actions: String(localized: "Action Palette")
        case .scrolling: String(localized: "Scrolling")
        case .advanced: String(localized: "Advanced")
        case .vim: String(localized: "VIM Mode")
        }
    }

    /// One sentence under the page title: what this page is for, in the user's words.
    var summary: String {
        switch self {
        case .general:
            String(localized: "Turn Mouseless on or off, start it at login, and find the setup guide.")
        case .activation:
            String(localized: "The keys you hold to command the pointer, and what a quick tap does.")
        case .keyboard:
            String(
                localized: "Which key moves, clicks, scrolls and opens each mode while you hold the activation keys."
            )
        case .clicks:
            String(localized: "Send other buttons, double clicks or ⌘-clicks from a key, separately for each mode.")
        case .pointer:
            String(localized: "How fast the pointer moves while you hold a movement key.")
        case .hints:
            String(localized: "Labels on everything clickable. Type a label to click it.")
        case .grid:
            String(localized: "Two keys jump the pointer anywhere on screen, even where there is nothing to click.")
        case .actions:
            String(localized: "Search buttons and menu commands by name and run them.")
        case .scrolling:
            String(localized: "Pick a scroll area with a hint and drive it with keys; set how fast keys scroll.")
        case .advanced:
            String(localized: "Compatibility with hard-to-read apps, and tools for reporting problems.")
        case .vim:
            String(localized: "Modal editing-style control without holding a key. Not ready for daily use.")
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .activation: "keyboard.badge.ellipsis"
        case .keyboard: "keyboard.fill"
        case .clicks: "cursorarrow.click.2"
        case .pointer: "cursorarrow.motionlines"
        case .hints: "character.textbox"
        case .grid: "square.grid.3x3.fill"
        case .actions: "command"
        case .scrolling: "scroll.fill"
        case .advanced: "wrench.and.screwdriver.fill"
        case .vim: "character.cursor.ibeam"
        }
    }

    /// Tile color, System Settings style. System colors only; the symbol on top is always white.
    var tint: Color {
        switch self {
        case .general: .gray
        case .activation: .indigo
        case .keyboard: .blue
        case .clicks: .pink
        case .pointer: .purple
        case .hints: .orange
        case .grid: .teal
        case .actions: .green
        case .scrolling: .cyan
        case .advanced: .gray
        case .vim: .brown
        }
    }

    var isExperimental: Bool {
        self == .vim
    }
}

// MARK: - SettingsSectionIcon

/// Rounded color tile with a white symbol — the System Settings sidebar idiom.
struct SettingsSectionIcon: View {
    let section: SettingsSection
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: section.symbolName)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(section.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}
