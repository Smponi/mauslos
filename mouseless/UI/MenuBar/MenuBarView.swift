import SwiftUI

// MARK: - MenuBarActions

struct MenuBarActions {
    var openSettings: () -> Void = {}
    var showSetup: () -> Void = {}
    /// Setup guide at the permission step.
    var grantAccess: () -> Void = {}
    var quit: () -> Void = {}
}

// MARK: - MenuBarView

/// The menu bar popover, built like a Control Center module (ADR 0012): who am I and am I on (switch), what needs
/// attention (cards), what can I press (key caps), then menu-style commands. Sized by its content; state changes
/// update it in place. Arrow keys move between rows, Return/Space activate; ⌘, and ⌘Q come from the app menu
/// (`MouselessApp.commands`), which works because the popover activates Mouseless while open.
struct MenuBarView: View {
    // MARK: - Internal

    let model: MouselessStatusModel
    var actions = MenuBarActions()

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 0) {
            MenuBarHeader(status: status, isFocused: showsFocus && focus == .toggle) {
                model.setEnabled($0)
            }
            .focusable()
            .focused($focus, equals: .toggle)
            .onKeyPress(keys: [.return, .space]) { _ in
                model.setEnabled(!status.isSwitchOn)
                return .handled
            }

            cards(for: status)

            MenuSeparator()

            if status.showsSetupInsteadOfToggle {
                Text("Once access is granted, your shortcuts appear here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            } else {
                ShortcutOverview(settings: settings, layout: layoutMonitor.layout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            MenuSeparator()

            VStack(spacing: 0) {
                row(.settings, String(localized: "Settings…"), shortcut: "⌘,", action: actions.openSettings)
                row(.setup, String(localized: "Setup Guide…"), action: actions.showSetup)
                MenuSeparator().padding(.vertical, 4)
                row(.quit, String(localized: "Quit Mouseless"), shortcut: "⌘Q", action: actions.quit)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
        }
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .focusEffectDisabled()
        .defaultFocus($focus, .toggle)
        .onKeyPress(keys: [.downArrow, .upArrow]) { press in
            showsFocus = true
            moveFocus(down: press.key == .downArrow)
            return .handled
        }
    }

    // MARK: - Private

    private enum FocusTarget: Hashable, CaseIterable {
        case toggle
        case settings
        case setup
        case quit
    }

    @ObservedObject private var settings = UserSettings.shared
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared
    @FocusState private var focus: FocusTarget?
    /// The focus highlight appears only after the first arrow key, like a menu.
    @State private var showsFocus = false

    @ViewBuilder
    private func cards(for status: MenuBarStatus) -> some View {
        let notice = settings.pendingActivationChangeNotice
        if status.kind == .needsPermission || status.kind == .failed || notice != nil {
            VStack(spacing: 8) {
                if status.kind == .needsPermission {
                    MenuBarCard(
                        symbolName: "lock.shield",
                        title: String(localized: "Accessibility access needed"),
                        message: String(
                            localized: "Without it, Mouseless can’t see your keys or the controls on screen."
                        ),
                        actionTitle: String(localized: "Grant Access…"),
                        action: actions.grantAccess
                    )
                }
                if status.kind == .failed {
                    MenuBarCard(
                        symbolName: "exclamationmark.triangle",
                        title: status.title,
                        message: String(localized: "A mouse button Mouseless was holding could not be released."),
                        actionTitle: String(localized: "Try Again")
                    ) {
                        model.onToggle()
                    }
                }
                if let notice {
                    ActivationChangeNoticeView(
                        notice: notice,
                        activation: settings.activationModifiers,
                        onDismiss: { settings.dismissActivationChangeNotice() },
                        onOpenSettings: {
                            settings.dismissActivationChangeNotice()
                            actions.openSettings()
                        }
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    private func row(
        _ target: FocusTarget,
        _ title: String,
        shortcut: String? = nil,
        action: @escaping () -> Void
    )
        -> some View {
        MenuRow(title: title, shortcut: shortcut, isFocused: showsFocus && focus == target, action: action)
            .focusable()
            .focused($focus, equals: target)
            .onKeyPress(keys: [.return, .space]) { _ in
                action()
                return .handled
            }
    }

    private func moveFocus(down: Bool) {
        let order = FocusTarget.allCases
        guard let current = focus, let index = order.firstIndex(of: current) else {
            focus = down ? order.first : order.last
            return
        }
        let next = (index + (down ? 1 : order.count - 1)) % order.count
        focus = order[next]
    }
}

// MARK: - MenuBarHeader

private struct MenuBarHeader: View {
    let status: MenuBarStatus
    let isFocused: Bool
    let setEnabled: (Bool) -> Void

    var body: some View {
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
            Toggle(isOn: Binding(get: { status.isSwitchOn }, set: setEnabled)) {
                Text(verbatim: "Mouseless")
            }
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(!status.isToggleEnabled)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.tint, lineWidth: 2)
                .padding(3)
                .opacity(isFocused ? 1 : 0)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Mouseless"))
        .accessibilityValue(status.switchValue + ", " + status.title)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { setEnabled(!status.isSwitchOn) }
    }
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
/// Shared by the popover and Settings → General.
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

// MARK: - MenuBarCard

private struct MenuBarCard: View {
    let symbolName: String
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbolName)
                .font(.title3)
                .foregroundStyle(.orange)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - MenuRow

/// A menu-item-style command row: highlight on hover or keyboard focus, shortcut right-aligned.
private struct MenuRow: View {
    // MARK: - Internal

    let title: String
    let shortcut: String?
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let shortcut {
                Text(shortcut)
                    .foregroundStyle(isHighlighted ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
        }
        .font(.body)
        .foregroundStyle(isHighlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHighlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    // MARK: - Private

    @State private var isHovering = false

    private var isHighlighted: Bool {
        isHovering || isFocused
    }
}

// MARK: - MenuSeparator

private struct MenuSeparator: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 14)
    }
}
