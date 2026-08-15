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
        GroupBox {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(VIMExperimentalPolicy.badge.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)

                    Text(VIMExperimentalPolicy.title)
                        .font(.headline)

                    Text(VIMExperimentalPolicy.warning)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(VIMExperimentalPolicy.badge). \(VIMExperimentalPolicy.title). " +
                VIMExperimentalPolicy.warning
        )
        .accessibilityHint("Review this warning before opting in.")
    }
}

// MARK: - VIMModeSettingsView

struct VIMModeSettingsView: View {
    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section {
                VIMExperimentalWarningView()
            }

            Section {
                Toggle(VIMExperimentalPolicy.optInLabel, isOn: Binding(
                    get: { settings.vimModeConfig.enabled },
                    set: {
                        settings.updateVIMEnabled($0)
                        SettingsNotification.postVIMSettingsChanged()
                    }
                ))
                .accessibilityLabel(VIMExperimentalPolicy.optInLabel)
                .accessibilityHint(VIMExperimentalPolicy.optInHint)

                Text(
                    "Opt in only if you accept the warning above. When enabled, Option+Esc switches between Insert " +
                        "and Normal mode; h/j/k/l move the pointer in Normal mode."
                )
                .font(.caption)
                .foregroundColor(.secondary)
            } header: {
                Text("Experimental VIM Mode")
            }

            Group {
                Section {
                    Picker("After Hint/Grid", selection: Binding(
                        get: { settings.vimModeConfig.exitModeTarget },
                        set: { settings.updateVIMExitTarget($0) }
                    )) {
                        ForEach(VIMExitTarget.allCases) { target in
                            Text(target.displayName).tag(target)
                        }
                    }

                    Text("Choose which mode to return to after completing a Hint or Grid action.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    Text("Exit Behavior")
                }

                Section {
                    KeyCaptureField(
                        label: "Leader Key",
                        keyCode: Binding(
                            get: { settings.vimModeConfig.leaderKey },
                            set: { settings.updateVIMLeaderKey($0) }
                        )
                    )

                    HStack {
                        Text("Timeout")
                            .frame(width: 80, alignment: .leading)

                        Slider(value: Binding(
                            get: { settings.vimModeConfig.leaderTimeout },
                            set: { settings.updateVIMLeaderTimeout($0) }
                        ), in: 0.3...3.0, step: 0.1)
                            .accessibilityLabel("Leader Key Timeout")

                        Text(String(format: "%.1fs", settings.vimModeConfig.leaderTimeout))
                            .frame(width: 40, alignment: .trailing)
                            .foregroundColor(.secondary)
                    }

                    Text("Leader sequences must be completed within this time.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    Text("Leader Key")
                }

                Section {
                    LeaderSequencesEditor()

                    Text("Press Leader key followed by the sequence to trigger the action.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    Text("Leader Sequences")
                }

                Section {
                    HStack(spacing: 4) {
                        MovementKeyDisplay(label: "H", direction: "←")
                        MovementKeyDisplay(label: "J", direction: "↓")
                        MovementKeyDisplay(label: "K", direction: "↑")
                        MovementKeyDisplay(label: "L", direction: "→")
                    }

                    Text("These keys move the cursor in Normal mode (without holding modifier).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    Text("Movement Keys")
                }

                Section {
                    Toggle("Show Mode Indicator", isOn: Binding(
                        get: { settings.vimModeConfig.indicatorEnabled },
                        set: {
                            settings.updateVIMIndicatorEnabled($0)
                            SettingsNotification.postVIMSettingsChanged()
                        }
                    ))
                    .accessibilityLabel("Show VIM Mode Indicator")

                    if settings.vimModeConfig.indicatorEnabled {
                        Picker("Position", selection: Binding(
                            get: { settings.vimModeConfig.indicatorPosition },
                            set: {
                                settings.updateVIMIndicatorPosition($0)
                                SettingsNotification.postVIMSettingsChanged()
                            }
                        )) {
                            ForEach(VIMIndicatorPosition.allCases) { pos in
                                Text(pos.displayName).tag(pos)
                            }
                        }
                    }
                } header: {
                    Text("Indicator")
                }

                Section {
                    AutoInsertAppsList()

                    Text(
                        "Apps where VIM mode automatically switches to Insert mode when focused. Useful for terminal emulators and code editors with their own VIM mode."
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                } header: {
                    Text("Auto-Insert Apps")
                }
            }
            .disabled(!settings.vimModeConfig.enabled)
        }
        .formStyle(.grouped)
    }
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

// MARK: - MovementKeyDisplay

struct MovementKeyDisplay: View {
    let label: String
    let direction: String

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
            Text(direction)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .frame(width: 36, height: 40)
        .background(Color.blue.opacity(0.15))
        .cornerRadius(6)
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
                        .foregroundColor(.red)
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
        panel.message = "Select an application to add to auto-insert list"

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

#if DEBUG
    struct VIMModeSettingsView_Previews: PreviewProvider {
        static var previews: some View {
            VIMModeSettingsView()
                .frame(width: 600, height: 600)
        }
    }
#endif
