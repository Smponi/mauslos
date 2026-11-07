import SwiftUI

// MARK: - GeneralSettingsPage

struct GeneralSettingsPage: View {
    // MARK: - Internal

    let statusModel: MouselessStatusModel?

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
                    Text("Mouseless starts in the menu bar when you log in.")
                }
                .setting(.launchAtLogin)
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

// MARK: - StatusRow

/// Same status and switch as the menu bar: symbol + words, never color alone.
private struct StatusRow: View {
    let model: MouselessStatusModel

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
