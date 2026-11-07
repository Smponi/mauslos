import SwiftUI

// MARK: - SettingsPage

/// One sidebar page: hero header, grouped form, optional "Restore Defaults" footer. Scrolls to and briefly
/// highlights the setting a search result points at.
struct SettingsPage<Content: View>: View {
    // MARK: - Lifecycle

    init(
        _ section: SettingsSection,
        isOn: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.section = section
        self.isOn = isOn
        self.content = content()
    }

    // MARK: - Internal

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    SettingsPageHeader(section: section, isOn: isOn)
                }
                content
                if section.restoresDefaults {
                    Section {} footer: {
                        restoreButton
                            .padding(.top, 8)
                    }
                }
            }
            .formStyle(.grouped)
            .onAppear { reveal(focus.target, with: proxy) }
            .onChange(of: focus.target) { _, target in reveal(target, with: proxy) }
        }
        .confirmationDialog(
            String(localized: "Restore the defaults for “\(section.title)”?"),
            isPresented: $confirmingRestore,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Restore Defaults"), role: .destructive) {
                store.restoreDefaults(section)
                AccessibilityNotification.Announcement(String(localized: "Defaults restored")).post()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("Only the settings on this page change.")
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
    @Environment(SettingsFocus.self) private var focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingRestore = false

    private let section: SettingsSection
    private let isOn: Binding<Bool>?
    private let content: Content

    private var restoreButton: some View {
        HStack {
            Spacer()
            Button(String(localized: "Restore Defaults…")) {
                confirmingRestore = true
            }
            .disabled(!store.canRestoreDefaults(section))
        }
    }

    private func reveal(_ target: SettingID?, with proxy: ScrollViewProxy) {
        guard let target, target.section == section else {
            return
        }
        if reduceMotion {
            proxy.scrollTo(target, anchor: .center)
        } else {
            withAnimation(.smooth(duration: 0.35)) {
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }
}

extension SettingsSection {
    /// Pages with a "Restore Defaults" button (`SettingsStore.restoreDefaults`).
    fileprivate var restoresDefaults: Bool {
        self != .vim && self != .general
    }
}

// MARK: - SettingsPageHeader

/// The block at the top of every page: big tile, title, one sentence, and the page's master switch if it has one.
struct SettingsPageHeader: View {
    let section: SettingsSection
    let isOn: Binding<Bool>?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SettingsSectionIcon(section: section, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(section.title)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if section.isExperimental {
                        ExperimentalBadge()
                    }
                }
                Text(section.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let isOn {
                Toggle(section.title, isOn: isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel(section.title)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - ExperimentalBadge

struct ExperimentalBadge: View {
    var body: some View {
        Text("Experimental")
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(.orange.opacity(0.6)))
    }
}

// MARK: - SettingsFocus

/// Which setting the last search result pointed at. Pages scroll to it; its row glows briefly.
@Observable
final class SettingsFocus {
    // MARK: - Internal

    private(set) var target: SettingID?
    private(set) var highlighted: SettingID?

    func reveal(_ setting: SettingID) {
        target = setting
        highlighted = setting
        clearTask?.cancel()
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else {
                return
            }
            self?.highlighted = nil
            self?.target = nil
        }
    }

    // MARK: - Private

    @ObservationIgnored private var clearTask: Task<Void, Never>?
}

// MARK: - Setting anchor

extension View {
    /// Marks a row as the home of `setting`: scroll target for search, plus the highlight while it is revealed.
    func setting(_ setting: SettingID) -> some View {
        modifier(SettingAnchor(setting: setting))
    }
}

// MARK: - SettingAnchor

private struct SettingAnchor: ViewModifier {
    // MARK: - Internal

    let setting: SettingID

    func body(content: Content) -> some View {
        content
            .id(setting)
            .listRowBackground(
                focus.highlighted == setting
                    ? RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.18))
                    : nil
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: focus.highlighted == setting)
    }

    // MARK: - Private

    @Environment(SettingsFocus.self) private var focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

// MARK: - ValueLabel

/// Trailing, monospaced value next to a slider ("1 250 pt/s", "85 %").
struct ValueLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(minWidth: 56, alignment: .trailing)
            .accessibilityHidden(true)
    }
}

// MARK: - KeyCapRow

/// Key caps for bound keys, layout-aware. Empty bindings read "Not set".
struct KeyCapRow: View {
    let labels: [String]

    var body: some View {
        if labels.isEmpty {
            Text("Not set")
                .foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 4) {
                ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                    KeyCap(label: label)
                }
            }
        }
    }
}
