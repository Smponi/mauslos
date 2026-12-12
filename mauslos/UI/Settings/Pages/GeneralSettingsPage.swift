import SwiftUI

// MARK: - GeneralSettingsPage

struct GeneralSettingsPage: View {
    // MARK: - Internal

    let statusModel: MauslosStatusModel?

    var body: some View {
        @Bindable var store = store
        SettingsPage(.general) {
            if let statusModel {
                Section {
                    StatusRow(model: statusModel)
                        .setting(.enabled)
                }
            }

            Section {
                ShortcutOverview(settings: .shared, layout: layoutMonitor.layout, showsTitle: false)
                    .padding(.vertical, 4)
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Change them on the Activation and Keys pages.")
            }

            Section {
                Toggle(isOn: $store.launchAtLoginEnabled) {
                    Text(SettingID.launchAtLogin.title)
                    Text("Mauslos starts in the menu bar when you log in.")
                }
                .setting(.launchAtLogin)
            }

            if let updater = statusModel?.updater {
                UpdatesSection(updater: updater)
            }

            Section {
                LabeledContent {
                    Button(String(localized: "Open…")) {
                        statusModel?.onShowSetupGuide()
                    }
                    .disabled(statusModel == nil)
                } label: {
                    Text(SettingID.setupGuide.title)
                    Text("Permission, activation keys and a short practice — the same steps as on first launch.")
                }
                .setting(.setupGuide)
            } header: {
                Text("Help")
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared
}

// MARK: - UpdatesSection

/// Sparkle keeps its own preference; the toggle reads it once and writes through.
private struct UpdatesSection: View {
    // MARK: - Lifecycle

    init(updater: any AppUpdating) {
        self.updater = updater
        _automaticChecks = State(initialValue: updater.automaticallyChecksForUpdates)
    }

    // MARK: - Internal

    let updater: any AppUpdating

    var body: some View {
        Section {
            Toggle(isOn: $automaticChecks) {
                Text(SettingID.automaticUpdates.title)
                Text("Once a day, Mauslos asks GitHub whether a newer version exists. Nothing else is sent.")
            }
            .setting(.automaticUpdates)
            .onChange(of: automaticChecks) { _, enabled in
                updater.automaticallyChecksForUpdates = enabled
            }
            LabeledContent {
                Button(String(localized: "Check Now…")) {
                    updater.checkForUpdates()
                }
            } label: {
                Text(SettingID.checkForUpdates.title)
                Text(Self.versionText)
            }
            .setting(.checkForUpdates)
        } header: {
            Text("Updates")
        }
    }

    // MARK: - Private

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return String(localized: "You have version \(version) (\(build)).")
    }

    @State private var automaticChecks: Bool
}

// MARK: - StatusRow

/// Same status and switch as the menu bar: symbol + words, never color alone.
private struct StatusRow: View {
    let model: MauslosStatusModel

    var body: some View {
        let status = model.status
        LabeledContent {
            HStack(spacing: 10) {
                if !status.isToggleEnabled {
                    ProgressView().controlSize(.small)
                }
                if status.showsSetupInsteadOfToggle {
                    Button(String(localized: "Grant Access…")) { model.onShowSetup() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Toggle(SettingID.enabled.title, isOn: Binding(
                        get: { status.isSwitchOn },
                        set: { model.setEnabled($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(!status.isToggleEnabled)
                }
            }
        } label: {
            Text(SettingID.enabled.title)
            StatusLabel(status: status)
        }
    }
}
