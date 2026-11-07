import SwiftUI

// MARK: - AdvancedSettingsPage

/// App compatibility (how deep and how hard the scanner looks) and diagnostics.
struct AdvancedSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.advanced) {
            Section {
                Toggle(isOn: $store.electronAccessibilityEnabled) {
                    Text(SettingID.electron.title)
                    Text("""
                    Turns on accessibility in Electron and Chromium apps (VS Code, Slack, Discord…) so hints and the \
                    Action Palette can see their controls. Some window managers notice the change.
                    """)
                }
                .setting(.electron)

                Toggle(isOn: $store.experimentalHeuristicsEnabled) {
                    HStack(spacing: 6) {
                        Text(SettingID.heuristics.title)
                        ExperimentalBadge()
                    }
                    Text("""
                    Guesses clickable spots from size and layout in apps that describe themselves poorly (Obsidian…). \
                    Can label things that are not clickable.
                    """)
                }
                .setting(.heuristics)

                LabeledContent {
                    Stepper(value: $store.hintScanningDepth, in: 5...50) {
                        Text("\(store.hintScanningDepth)")
                            .monospacedDigit()
                    }
                } label: {
                    Text(SettingID.scanDepth.title)
                    scanDepthHelp
                }
                .setting(.scanDepth)
            } header: {
                Text("App Compatibility")
            }

            Section {
                Toggle(isOn: $store.showDebugOverlay) {
                    Text(SettingID.debugOverlay.title)
                    Text("Shows the current mode and the last action in a small panel.")
                }
                .setting(.debugOverlay)

                Toggle(isOn: $store.loggingEnabled) {
                    Text(SettingID.logging.title)
                    Text("Writes counts and timings to the system log — never what is on screen or what you type.")
                }
                .setting(.logging)

                if store.loggingEnabled {
                    Picker(selection: $store.loggingLevel) {
                        ForEach(LogLevel.allCases, id: \.rawValue) { level in
                            Text(level.localizedLabel).tag(level.rawValue)
                        }
                    } label: {
                        Text("Log Level")
                        Text("Open Console.app and filter for “mouseless”.")
                    }
                }
            } header: {
                Text("Diagnostics")
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store

    @ViewBuilder private var scanDepthHelp: some View {
        if store.hintScanningDepth > UserSettings.Default.hintScanningDepth {
            Text("Deep scans find more nested controls but take noticeably longer.")
                .foregroundStyle(.orange)
        } else {
            Text("How deep Mouseless looks into nested controls. Default: 30.")
        }
    }
}

// MARK: - LogLevel + localizedLabel

extension LogLevel {
    var localizedLabel: String {
        switch self {
        case .debug: String(localized: "Debug")
        case .info: String(localized: "Info")
        case .warn: String(localized: "Warning")
        case .error: String(localized: "Error")
        }
    }
}
