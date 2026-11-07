import AppKit
import SwiftUI

// MARK: - ClickSettingsPage

/// Per-mode click mappings: which key sends which button, click count and modifiers.
struct ClickSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        SettingsPage(.clicks) {
            Section {
                Picker(String(localized: "Mode"), selection: $selectedMode) {
                    ForEach(UserSettings.ClickConfigMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .setting(.clickMappings)

                let configs = store.clickConfigs(for: selectedMode)
                if configs.isEmpty {
                    Text("No custom clicks in this mode yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(configs.keys.sorted(), id: \.self) { keyCode in
                        if let config = configs[keyCode] {
                            ClickMappingRow(keyCode: keyCode, config: config) {
                                store.removeClickConfig(mode: selectedMode, keyCode: keyCode)
                            }
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label(String(localized: "Add Click…"), systemImage: "plus")
                    }
                }
            } header: {
                Text(SettingID.clickMappings.title)
            } footer: {
                Text(footer)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddClickMappingSheet(mode: selectedMode, isPresented: $showingAddSheet)
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
    @State private var selectedMode: UserSettings.ClickConfigMode = .normal
    @State private var showingAddSheet = false

    private var footer: String {
        switch selectedMode {
        case .normal:
            String(localized: "Keys you hold with the activation keys. Add ⌘ or ⇧ to send ⌘-click or ⇧-click.")
        case .grid:
            String(
                localized: "Keys that click after a grid cell is chosen. To drag, bind “Grid Mode (Drag)” on the Keys page."
            )
        case .hint:
            String(localized: "Keys that click a hint target. To drag, bind “Hint Mode (Drag)” on the Keys page.")
        }
    }
}

// MARK: - ClickMappingRow

private struct ClickMappingRow: View {
    let keyCode: UInt16
    let config: ClickActionConfig
    let remove: () -> Void

    var body: some View {
        LabeledContent {
            Button(role: .destructive, action: remove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Remove \(config.localizedName)"))
        } label: {
            HStack(spacing: 10) {
                KeyCap(label: KeyCodeHelper.character(for: keyCode))
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(config.localizedName)
            }
        }
    }
}

// MARK: - AddClickMappingSheet

struct AddClickMappingSheet: View {
    // MARK: - Internal

    let mode: UserSettings.ClickConfigMode

    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent(String(localized: "Key")) {
                        Button {
                            isRecordingKey ? stopRecording() : startRecording()
                        } label: {
                            if isRecordingKey {
                                Text("Press a key…")
                            } else if let recordedKeyCode {
                                Text(KeyCodeHelper.character(for: recordedKeyCode))
                            } else {
                                Text("Record Key")
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(isRecordingKey ? .accentColor : nil)
                    }
                    Picker(String(localized: "Button"), selection: $selectedButton) {
                        ForEach(MouseButton.allCases) { button in
                            Text(button.localizedLabel).tag(button)
                        }
                    }
                    Picker(String(localized: "Clicks"), selection: $selectedClickType) {
                        ForEach(ClickType.allCases) { type in
                            Text(type.localizedLabel).tag(type)
                        }
                    }
                }
                Section {
                    Toggle("⌘ Command", isOn: $modifierCommand)
                    Toggle("⇧ Shift", isOn: $modifierShift)
                    Toggle("⌥ Option", isOn: $modifierOption)
                    Toggle("⌃ Control", isOn: $modifierControl)
                } header: {
                    Text("Send With Modifiers")
                }
            }
            .formStyle(.grouped)

            HStack {
                Button(String(localized: "Cancel")) {
                    stopRecording()
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(String(localized: "Add")) {
                    saveMapping()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(recordedKeyCode == nil)
            }
            .padding()
        }
        .frame(minWidth: 380, minHeight: 420)
        .onDisappear(perform: stopRecording)
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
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
            if event.keyCode != 0x35 { // Esc cancels
                recordedKeyCode = event.keyCode
            }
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
        store.updateClickConfig(
            mode: mode,
            keyCode: keyCode,
            config: ClickActionConfig(
                mouseButton: selectedButton,
                clickType: selectedClickType,
                intentionalModifiers: modifierFlags
            )
        )
        stopRecording()
        isPresented = false
    }
}

// MARK: - Localized names

extension UserSettings.ClickConfigMode {
    var localizedTitle: String {
        switch self {
        case .normal: String(localized: "Pointer")
        case .grid: String(localized: "Grid")
        case .hint: String(localized: "Hints")
        }
    }
}

extension MouseButton {
    var localizedLabel: String {
        switch self {
        case .left: String(localized: "Left Button")
        case .right: String(localized: "Right Button")
        case .middle: String(localized: "Middle Button")
        case .button4: String(localized: "Button 4")
        case .button5: String(localized: "Button 5")
        }
    }
}

extension ClickType {
    var localizedLabel: String {
        switch self {
        case .single: String(localized: "Single Click")
        case .double: String(localized: "Double Click")
        case .triple: String(localized: "Triple Click")
        }
    }
}

extension ClickActionConfig {
    /// "⌘ Double Click · Left Button"
    var localizedName: String {
        let flags = CGEventFlags(rawValue: intentionalModifiers)
        let symbols = [
            (CGEventFlags.maskControl, "⌃"),
            (.maskAlternate, "⌥"),
            (.maskShift, "⇧"),
            (.maskCommand, "⌘"),
        ]
        .filter { flags.contains($0.0) }
        .map(\.1)
        .joined()
        let click = symbols.isEmpty ? clickType.localizedLabel : "\(symbols) \(clickType.localizedLabel)"
        return "\(click) · \(mouseButton.localizedLabel)"
    }
}
