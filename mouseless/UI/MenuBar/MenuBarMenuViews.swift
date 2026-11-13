import SwiftUI

// MARK: - MenuBarActions

struct MenuBarActions {
    var openSettings: () -> Void = {}
    var showSetup: () -> Void = {}
    /// Setup guide at the permission step.
    var grantAccess: () -> Void = {}
    var quit: () -> Void = {}
}

// MARK: - MenuBarMenuMetrics

enum MenuBarMenuMetrics {
    /// Width of the SwiftUI rows; native items follow it (the menu is as wide as its widest item).
    static let contentWidth: CGFloat = 300
    /// Matches the text inset of native menu items.
    static let horizontalInset: CGFloat = 14
}

// MARK: - MenuBarHeaderView

/// First row of the status item menu: app icon, name, status in words (ADR 0012). Display only; the pause/resume
/// command below it is a native item. Observes the model, so a transition updates it while the menu is open.
struct MenuBarHeaderView: View {
    let model: MouselessStatusModel

    var body: some View {
        let status = model.status
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "Mouseless")
                    .font(.headline)
                StatusLabel(status: status)
            }
            Spacer(minLength: 8)
            if !status.isToggleEnabled {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
        .padding(.vertical, 6)
        .frame(width: MenuBarMenuMetrics.contentWidth, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.accessibilityLabel)
    }
}

// MARK: - MenuBarNoteView

/// Why the next menu item is there (missing access, failed pause, activation change). Display only; wraps.
struct MenuBarNoteView: View {
    let note: MenuBarNote

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: note.symbolName)
                .font(.title3)
                .foregroundStyle(.orange)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let title = note.title {
                    Text(title)
                        .font(.callout.weight(.semibold))
                }
                Text(note.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
        .padding(.vertical, 4)
        .frame(width: MenuBarMenuMetrics.contentWidth, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - MenuBarPlaceholderView

/// Secondary text in place of missing content, wrapped to the menu width. Display only.
struct MenuBarPlaceholderView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
            .padding(.vertical, 4)
            .frame(width: MenuBarMenuMetrics.contentWidth, alignment: .leading)
    }
}

// MARK: - MenuBarShortcutsView

/// The bound shortcuts as key caps inside the menu. Display only.
struct MenuBarShortcutsView: View {
    // MARK: - Internal

    var body: some View {
        ShortcutOverview(settings: settings, layout: layoutMonitor.layout)
            .padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
            .padding(.vertical, 4)
            .frame(width: MenuBarMenuMetrics.contentWidth, alignment: .leading)
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared
}

// MARK: - StatusLabel

/// Symbol + text, tinted by meaning. The words carry the state; the color only supports them.
struct StatusLabel: View {
    // MARK: - Internal

    let status: MenuBarStatus

    var body: some View {
        Label {
            Text(status.title)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: status.badgeSymbolName)
                .foregroundStyle(color)
        }
        .font(.callout)
        .symbolRenderingMode(.hierarchical)
        .contentTransition(.opacity)
    }

    // MARK: - Private

    private var color: Color {
        switch status.tone {
        case .positive: .green
        case .neutral: .secondary
        case .warning: .orange
        case .critical: .red
        }
    }
}

// MARK: - ShortcutOverview

/// Only bound actions, as layout-aware key caps. Movement gets its own row: four caps need the width.
/// Shared by the menu bar menu and Settings → General.
struct ShortcutOverview: View {
    @ObservedObject var settings: UserSettings

    let layout: KeyboardLayout?
    var showsTitle = true

    var body: some View {
        let hints = MenuBarKeyHint.hints { action in
            settings.keys(for: action).first.map { KeyCodeHelper.character(for: $0, in: layout) }
        }
        let movement = hints.first { $0.keyCaps.count > 1 }
        let singles = hints.filter { $0.keyCaps.count == 1 }
        VStack(alignment: .leading, spacing: 8) {
            if showsTitle {
                Text("Shortcuts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(MenuBarKeyHint.instruction(
                activation: settings.activationModifiers,
                tapShowsHints: settings.tapToShowHints && settings.hintModeEnabled
            ))
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)

            if let movement {
                ShortcutItem(hint: movement)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(Array(stride(from: 0, to: singles.count, by: 2)), id: \.self) { index in
                    GridRow {
                        ShortcutItem(hint: singles[index])
                        if index + 1 < singles.count {
                            ShortcutItem(hint: singles[index + 1])
                        }
                    }
                }
            }
        }
    }
}

// MARK: - ShortcutItem

private struct ShortcutItem: View {
    let hint: MenuBarKeyHint

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(Array(hint.keyCaps.enumerated()), id: \.offset) { _, cap in
                    KeyCap(label: cap)
                }
            }
            Text(hint.label)
                .font(.callout)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hint.label): \(hint.keys)")
    }
}
