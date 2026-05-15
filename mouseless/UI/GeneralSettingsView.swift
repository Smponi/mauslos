import SwiftUI

// MARK: - GeneralSettingsView

struct GeneralSettingsView: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .accessibilityLabel("Launch at Login")
                    .onAppear {
                        launchAtLogin = LaunchAtLoginManager.isEnabled
                    }
                    .onChange(of: launchAtLogin) { _, newValue in
                        LaunchAtLoginManager.setEnabled(newValue)
                    }
            }

            Section("Activation") {
                ActivationShortcutRecorder(
                    title: "Activation Shortcut",
                    selection: Binding(
                        get: { settings.activationModifiers },
                        set: { settings.updateActivationModifiers($0) }
                    )
                )
                Text("Hold this shortcut to enable Mouseless commands. 1, 2, or 3 modifier keys.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Modes") {
                Toggle("Hint Mode", isOn: $settings.hintModeEnabled)
                    .accessibilityLabel("Hint Mode")
                Toggle("Grid Mode", isOn: $settings.gridModeEnabled)
                    .accessibilityLabel("Grid Mode")
                Toggle("Action Mode", isOn: $settings.actionModeEnabled)
                    .accessibilityLabel("Action Mode")
                Toggle("Scroll Mode", isOn: $settings.scrollModeEnabled)
                    .accessibilityLabel("Scroll Mode")

                Text("Disabled modes cannot be triggered via keybindings or VIM sequences.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Cursor") {
                Slider(value: $settings.cursorSpeed, in: 5...50) {
                    Text("Speed")
                }
                .accessibilityLabel("Cursor Speed")
            }

            Section("Hint Mode") {
                HintKeyboardPickerView(characters: $settings.hintCharacters)

                // Depth Setting
                VStack(alignment: .leading) {
                    HStack {
                        Text("Scan Depth: \(settings.hintScanningDepth)")
                        Spacer()
                        Stepper("", value: $settings.hintScanningDepth, in: 5...50)
                            .accessibilityLabel("Scan Depth")
                    }

                    Text(
                        "Higher values find deeper nested elements but increase CPU usage and scan time significantly. Default is 15."
                    )
                    .font(.caption)
                    .foregroundColor(settings.hintScanningDepth > 20 ? .orange : .secondary)
                }

                // Hint Label Size
                VStack(alignment: .leading) {
                    HStack {
                        Text("Hint Label Size")
                        Spacer()
                        // Live preview
                        HintLabel(hint: "AB", typed: "A", scale: settings.hintLabelScale)
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.black.opacity(0.75))
                            )
                        Text(String(format: "%.0f%%", settings.hintLabelScale * 100))
                            .foregroundColor(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    Slider(value: $settings.hintLabelScale, in: 0.6...1.2, step: 0.05)
                        .accessibilityLabel("Hint Label Size")
                }
                Text("Adjust hint label size. Default: 85%")
                    .font(.caption)
                    .foregroundColor(.secondary)

                // Smart Cache Invalidation
                Toggle("Smart Cache Invalidation", isOn: $settings.uiChangeWatcherEnabled)
                    .accessibilityLabel("Smart Cache Invalidation")
                Text(
                    "Watches for UI changes to refresh hint cache automatically. Disable if you experience high CPU from notification-heavy apps (cache falls back to 30s TTL)."
                )
                .font(.caption)
                .foregroundColor(.secondary)

                // Electron Support
                Toggle("Enable Electron App Support", isOn: $settings.electronAccessibilityEnabled)
                    .accessibilityLabel("Electron App Support")
                Text(
                    "Enables accessibility for Electron apps (VS Code, Discord, Slack, etc.) by setting AXManualAccessibility. Required for Hint/Action mode to work in these apps."
                )
                .font(.caption)
                .foregroundColor(.secondary)

                // Experimental Heuristics
                Toggle("Experimental Heuristics", isOn: $settings.experimentalHeuristicsEnabled)
                    .accessibilityLabel("Experimental Heuristics")
                Text(
                    "Detects clickable elements using size/DOM patterns for apps with poor accessibility (Obsidian, etc.). May produce false positives."
                )
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Section("Action Mode") {
                Toggle("Show Hint Labels on Screen", isOn: $settings.actionModeShowHintLabels)
                    .accessibilityLabel("Show Hint Labels on Screen")
                Text("Display visual hint labels at UI element positions.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Toggle("Include Menu Bar Items", isOn: $settings.actionModeIncludeMenuBar)
                    .accessibilityLabel("Include Menu Bar Items")
                Text("Scan and include menu bar items in action mode.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if settings.actionModeIncludeMenuBar {
                    Toggle("Include System Menu Items", isOn: $settings.actionModeIncludeSystemMenu)
                        .accessibilityLabel("Include System Menu Items")
                    Text("Include Apple menu items (About, Settings, etc.) in search.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Appearance") {
                Toggle("Animations", isOn: $settings.animationsEnabled)
                    .accessibilityLabel("Animations")
                Text("Disable to turn off all overlay animations (fade, scale transitions).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Developer") {
                Toggle("Show Debug Overlay", isOn: $settings.showDebugOverlay)
                    .accessibilityLabel("Show Debug Overlay")
                    .onChange(of: settings.showDebugOverlay) { _, _ in
                        SettingsNotification.postDebugOverlayChanged()
                    }

                Toggle("Enable Debug Logging", isOn: $settings.loggingEnabled)
                    .accessibilityLabel("Enable Debug Logging")

                if settings.loggingEnabled {
                    Picker("Log Level", selection: $settings.loggingLevel) {
                        ForEach(LogLevel.allCases, id: \.rawValue) { level in
                            Text(level.label).tag(level.rawValue)
                        }
                    }

                    Text("View logs in Console.app (filter: mouseless)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Private

    @State private var launchAtLogin = false
}
