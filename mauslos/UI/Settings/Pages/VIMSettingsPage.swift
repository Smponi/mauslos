import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - VIMExperimentalPolicy

enum VIMExperimentalPolicy {
    static let badge = "Experimental"
    static let title = "Not production-ready"
    static let warning =
        "VIM Mode can cause unexpected behavior, including duplicated actions. A production-ready redesign is " +
        "planned for V2."
    static let optInLabel = "Enable Experimental VIM Mode"
    static let optInHint =
        "Starts experimental VIM focus monitoring and keyboard routing. Disable it to stop those resources."
}

// MARK: - VIMExperimentalWarningView

private struct VIMExperimentalWarningView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(VIMExperimentalPolicy.title))
                    .font(.headline)
                Text(LocalizedStringKey(VIMExperimentalPolicy.warning))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Review this warning before opting in."))
    }
}

// MARK: - VIMSettingsPage

/// Experimental VIM mode: warning first, explicit opt-in, everything else disabled until then (Invariant 10).
/// The editors below keep their own `UserSettings` bindings; they exist only while this page is shown.
struct VIMSettingsPage: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        SettingsPage(.vim) {
            Section {
                VIMExperimentalWarningView()

                Toggle(isOn: Binding(get: { store.vimModeEnabled }, set: { store.setVIMEnabled($0) })) {
                    Text(LocalizedStringKey(VIMExperimentalPolicy.optInLabel))
                    Text("""
                    When on, ⌥ Esc switches between Insert and Normal mode; in Normal mode h, j, k and l move the \
                    pointer.
                    """)
                }
                .accessibilityHint(Text(LocalizedStringKey(VIMExperimentalPolicy.optInHint)))
                .setting(.vimMode)
            }

            Group {
                Section {
                    Picker(String(localized: "After Hint or Grid"), selection: Binding(
                        get: { settings.vimModeConfig.exitModeTarget },
                        set: { settings.updateVIMExitTarget($0) }
                    )) {
                        ForEach(VIMExitTarget.allCases) { target in
                            Text(target.displayName).tag(target)
                        }
                    }
                } header: {
                    Text("Exit Behavior")
                }

                Section {
                    KeyCaptureField(
                        label: String(localized: "Leader Key"),
                        keyCode: Binding(
                            get: { settings.vimModeConfig.leaderKey },
                            set: { settings.updateVIMLeaderKey($0) }
                        )
                    )
                    LabeledContent(String(localized: "Timeout")) {
                        HStack {
                            Slider(value: Binding(
                                get: { settings.vimModeConfig.leaderTimeout },
                                set: { settings.updateVIMLeaderTimeout($0) }
                            ), in: 0.3...3.0, step: 0.1) {
                                Text("Leader Key Timeout")
                            }
                            .labelsHidden()
                            .frame(maxWidth: 220)
                            ValueLabel(text: String(format: "%.1f s", settings.vimModeConfig.leaderTimeout))
                        }
                    }
                    LeaderSequencesEditor()
                } header: {
                    Text("Leader Key")
                } footer: {
                    Text("Press the leader key, then a sequence, within the timeout.")
                }

                Section {
                    Toggle(String(localized: "Show Mode Indicator"), isOn: Binding(
                        get: { settings.vimModeConfig.indicatorEnabled },
                        set: {
                            settings.updateVIMIndicatorEnabled($0)
                            SettingsNotification.postVIMSettingsChanged()
                        }
                    ))
                    if settings.vimModeConfig.indicatorEnabled {
                        Picker(String(localized: "Position"), selection: Binding(
                            get: { settings.vimModeConfig.indicatorPosition },
                            set: {
                                settings.updateVIMIndicatorPosition($0)
                                SettingsNotification.postVIMSettingsChanged()
                            }
                        )) {
                            ForEach(VIMIndicatorPosition.allCases) { position in
                                Text(position.displayName).tag(position)
                            }
                        }
                    }
                } header: {
                    Text("Indicator")
                }

                Section {
                    AutoInsertAppsList()
                } header: {
                    Text("Auto-Insert Apps")
                } footer: {
                    Text("""
                    VIM switches to Insert mode when these apps are focused — useful for terminals and editors with \
                    their own VIM mode.
                    """)
                }
            }
            .disabled(!store.vimModeEnabled)
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
}

// MARK: - LeaderSequencesEditor

struct LeaderSequencesEditor: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if sortedSequences.isEmpty {
                Text("No sequences configured")
                    .foregroundColor(.secondary)
                    .font(.caption)
            } else {
                ForEach(sortedSequences, id: \.0) { action, vimAction in
                    LeaderSequenceEditorRow(
                        action: action,
                        vimAction: vimAction
                    ) {
                        settings.removeVIMLeaderSequence(action)
                    }
                }
            }

            Button {
                showingAddSheet = true
            } label: {
                Label("Add Sequence", systemImage: "plus.circle")
            }
            .buttonStyle(.bordered)
            .sheet(isPresented: $showingAddSheet) {
                AddLeaderSequenceView(isPresented: $showingAddSheet)
            }
        }
    }

    // MARK: - Private

    @State private var showingAddSheet = false

    private var sortedSequences: [(LeaderAction, VIMAction)] {
        settings.vimModeConfig.leaderSequences.sorted { $0.key.keys.first ?? 0 < $1.key.keys.first ?? 0 }
    }
}

// MARK: - AutoInsertAppsList

struct AutoInsertAppsList: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if sortedApps.isEmpty {
                Text("No apps configured")
                    .foregroundColor(.secondary)
                    .font(.caption)
            } else {
                ForEach(sortedApps, id: \.self) { bundleID in
                    HStack {
                        if let icon = appIcon(for: bundleID) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                        }

                        Text(appName(for: bundleID))
                            .font(.body)

                        Text(bundleID)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Button {
                            settings.removeVIMAutoInsertApp(bundleID)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(appName(for: bundleID))"))
                    }
                    .padding(.vertical, 2)
                }
            }

            Button {
                pickApplication()
            } label: {
                Label("Add App", systemImage: "plus.circle")
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Private

    @State private var showingAppPicker = false

    private var sortedApps: [String] {
        Array(settings.vimModeConfig.autoInsertBundleIDs).sorted()
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = String(localized: "Choose an app that should start in Insert mode")

        if panel.runModal() == .OK, let url = panel.url {
            if let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier {
                settings.addVIMAutoInsertApp(bundleID)
            }
        }
    }

    private func appIcon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private func appName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID.components(separatedBy: ".").last ?? bundleID
        }
        return url.deletingPathExtension().lastPathComponent
    }
}
