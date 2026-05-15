import AppKit
import SwiftUI

// MARK: - ClickActionsSettingsView

struct ClickActionsSettingsView: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section {
                Picker("Configure", selection: $selectedMode) {
                    ForEach(UserSettings.ClickConfigMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text("Customize click actions per mode. Add modifiers to send ⌘+Click, ⇧+Click, etc.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text("Mode")
            }

            Section {
                ClickMappingList(mode: selectedMode)

                Button {
                    showingAddSheet = true
                } label: {
                    Label("Add Click Mapping", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
            } header: {
                Text("Click Mappings")
            }

            // Drag mode info (only for Grid/Hint modes)
            if selectedMode == .grid || selectedMode == .hint {
                Section {
                    Text(
                        "To drag-and-drop, map a hotkey to '\(selectedMode == .grid ? "Grid Mode (Drag)" : "Hint Mode (Drag)")' in your keybindings. When activated, the drag starts at your current cursor position - then select the target to drop."
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                } header: {
                    Text("Drag & Drop")
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAddSheet) {
            AddClickMappingSheet(mode: selectedMode, isPresented: $showingAddSheet)
        }
    }

    // MARK: - Private

    @State private var selectedMode: UserSettings.ClickConfigMode = .normal
    @State private var showingAddSheet = false
}

// MARK: - ClickMappingList

struct ClickMappingList: View {
    // MARK: - Internal

    let mode: UserSettings.ClickConfigMode

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        if configs.isEmpty {
            Text("No custom click mappings for this mode")
                .foregroundColor(.secondary)
                .font(.caption)
                .padding(.vertical, 8)
        } else {
            ForEach(Array(configs.keys.sorted()), id: \.self) { keyCode in
                if let config = configs[keyCode] {
                    HStack(spacing: 12) {
                        Text(keyCodeLabel(keyCode))
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 70, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.1))
                            .cornerRadius(6)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(config.displayName)
                                .font(.body)
                        }

                        Spacer()

                        Button {
                            settings.removeClickConfig(mode: mode, keyCode: keyCode)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(.red)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Private

    private var configs: [UInt16: ClickActionConfig] {
        switch mode {
        case .normal: settings.modeClickConfig.normalMode
        case .grid: settings.modeClickConfig.gridMode
        case .hint: settings.modeClickConfig.hintMode
        }
    }

    private func keyCodeLabel(_ code: UInt16) -> String {
        switch code {
        case 0x31: "Space"
        case 0x24: "Return"
        case 0x0C: "Q"
        case 0x0D: "W"
        case 0x0E: "E"
        case 0x0F: "R"
        case 0x00: "A"
        case 0x01: "S"
        case 0x02: "D"
        case 0x03: "F"
        default: String(format: "0x%02X", code)
        }
    }
}

// MARK: - AddClickMappingSheet

struct AddClickMappingSheet: View {
    // MARK: - Internal

    let mode: UserSettings.ClickConfigMode

    @Binding var isPresented: Bool
    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        VStack(spacing: 20) {
            Text("Add Click Mapping")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                Text("Press key to map:")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if isRecordingKey {
                    Button("Press any key...") {
                        stopRecording()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                } else {
                    Button(recordedKeyCode.map { keyLabel($0) } ?? "Record Key") {
                        startRecording()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                }
            }

            Divider()

            Picker("Mouse Button", selection: $selectedButton) {
                ForEach(MouseButton.allCases) { button in
                    Text(button.label).tag(button)
                }
            }

            Picker("Click Type", selection: $selectedClickType) {
                ForEach(ClickType.allCases) { type in
                    Text(type.label).tag(type)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Modifiers to send WITH click:")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Toggle("⌘ Command", isOn: $modifierCommand)
                Toggle("⇧ Shift", isOn: $modifierShift)
                Toggle("⌥ Option", isOn: $modifierOption)
                Toggle("⌃ Control", isOn: $modifierControl)
            }

            Spacer()

            HStack {
                Button("Cancel") {
                    stopRecording()
                    isPresented = false
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Add") {
                    saveMapping()
                }
                .buttonStyle(.borderedProminent)
                .disabled(recordedKeyCode == nil)
            }
        }
        .padding()
        .frame(width: 400, height: 480)
    }

    // MARK: - Private

    @State private var isRecordingKey = false
    @State private var recordedKeyCode: UInt16?
    @State private var selectedButton: MouseButton = .left
    @State private var selectedClickType: ClickType = .single
    @State private var modifierCommand = false
    @State private var modifierShift = false
    @State private var modifierOption = false
    @State private var modifierControl = false
    @State private var monitor: Any?

    private func startRecording() {
        stopRecording()
        isRecordingKey = true

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 0x35 { // ESC
                stopRecording()
                return nil
            }

            recordedKeyCode = event.keyCode
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecordingKey = false
    }

    private func saveMapping() {
        guard let keyCode = recordedKeyCode else {
            return
        }

        var modifierFlags: UInt64 = 0
        if modifierCommand {
            modifierFlags |= CGEventFlags.maskCommand.rawValue
        }
        if modifierShift {
            modifierFlags |= CGEventFlags.maskShift.rawValue
        }
        if modifierOption {
            modifierFlags |= CGEventFlags.maskAlternate.rawValue
        }
        if modifierControl {
            modifierFlags |= CGEventFlags.maskControl.rawValue
        }

        let config = ClickActionConfig(
            mouseButton: selectedButton,
            clickType: selectedClickType,
            intentionalModifiers: modifierFlags
        )

        settings.updateClickConfig(mode: mode, keyCode: keyCode, config: config)

        stopRecording()
        isPresented = false
    }

    private func keyLabel(_ code: UInt16) -> String {
        switch code {
        case 0x31: "Space"
        case 0x24: "Return"
        case 0x0C: "Q"
        case 0x0D: "W"
        case 0x0E: "E"
        case 0x0F: "R"
        case 0x00: "A"
        case 0x01: "S"
        case 0x02: "D"
        case 0x03: "F"
        default: String(format: "Key 0x%02X", code)
        }
    }
}
