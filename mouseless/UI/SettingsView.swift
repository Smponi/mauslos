//
//  SettingsView.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Carbon
import SwiftUI

// MARK: - SettingsView

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gear") }
            KeybindingsSettingsView()
                .tabItem { Label("Controls", systemImage: "keyboard") }
            GridSettingsView()
                .tabItem { Label("Grid", systemImage: "square.grid.3x3") }
            ClickActionsSettingsView()
                .tabItem { Label("Clicks", systemImage: "cursorarrow.click") }
            ScrollSettingsView()
                .tabItem { Label("Scroll", systemImage: "scroll") }
            VIMModeSettingsView()
                .tabItem { Label("VIM", systemImage: "character.cursor.ibeam") }
        }
        .frame(width: 600, height: 550)
        .padding()
    }
}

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

// MARK: - GridSettingsView

struct GridSettingsView: View {
    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section("How It Works") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Press column key (home row) to select column")
                    Text("2. Press cell key to select cell & move cursor")
                    Text("3. Press key for fine position, or Space/Enter for center click")
                    Text("4. Use movement keys to fine-tune cursor position")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Section("Right-Click Modifier") {
                Picker("Hold to right-click", selection: $settings.gridRightClickModifierRaw) {
                    ForEach(ModifierKey.allCases) { mod in
                        Text(mod.label).tag(mod.rawValue)
                    }
                }

                Text("Hold this modifier when pressing Space/Enter or a position key to perform a right-click instead.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Column Keys (Home Row)") {
                HStack(spacing: 4) {
                    ForEach(0..<10, id: \.self) { col in
                        VStack(spacing: 2) {
                            Text(GridKeyMapping.columnCharacter(col))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                            Text("\(col + 1)")
                                .font(.system(size: 8))
                                .foregroundColor(.secondary)
                        }
                        .frame(width: 28, height: 32)
                        .background(GridColors.columnBaseColors[col].opacity(0.3))
                        .cornerRadius(4)
                    }
                }
            }

            Section("Cell Keys (All 3 Rows)") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(0..<10, id: \.self) { col in
                            Text(GridKeyMapping.cellCharacter(col))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 1-10")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 4) {
                        ForEach(10..<20, id: \.self) { idx in
                            Text(GridKeyMapping.cellCharacter(idx))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 11-20")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 4) {
                        ForEach(20..<30, id: \.self) { idx in
                            Text(GridKeyMapping.cellCharacter(idx))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 21-30")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - KeybindingsSettingsView

struct KeybindingsSettingsView: View {
    var body: some View {
        Form {
            Section("Movement") {
                KeyRecorder(action: .moveUp, label: "Up")
                KeyRecorder(action: .moveDown, label: "Down")
                KeyRecorder(action: .moveLeft, label: "Left")
                KeyRecorder(action: .moveRight, label: "Right")
            }
            Section("Actions") {
                KeyRecorder(action: .click, label: "Click")
                KeyRecorder(action: .rightClick, label: "Right Click")
                KeyRecorder(action: .hintMode, label: "Hint Mode")
                KeyRecorder(action: .gridMode, label: "Grid Mode")
                KeyRecorder(action: .actionMode, label: "Action Mode")
                KeyRecorder(action: .scrollMode, label: "Scroll Mode")
            }
            Section {
                KeyRecorder(action: .hintModeDrag, label: "Hint Mode (Drag)")
                KeyRecorder(action: .gridModeDrag, label: "Grid Mode (Drag)")

                Text("Drag modes start with mouse button held at current cursor. Select target to drop.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text("Drag & Drop")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - KeyRecorder

struct KeyRecorder: View {
    // MARK: - Internal

    let action: MouseAction
    let label: String

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            // Wir verwenden ein if-else, da Styles unterschiedliche Typen sind
            if isRecording {
                Button("Press Key...") {
                    stopRecording()
                }
                .buttonStyle(.borderedProminent) // Aktiviert (Blau)
            } else {
                Button(settings.keyLabel(for: action)) {
                    startRecording()
                }
                .buttonStyle(.bordered) // Standard
            }
        }
    }

    func startRecording() {
        // Sicherstellen, dass kein alter Monitor läuft
        stopRecording()

        isRecording = true

        // Wir fangen den Key-Down Event ab
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // ESC bricht die Aufnahme ab
            if event.keyCode == 0x35 {
                stopRecording()
                return nil
            }

            // Speichern
            settings.updateKeybinding(action: action, keyCode: event.keyCode)

            // Beenden
            stopRecording()

            // Wir geben nil zurück, damit die Taste nicht "getippt" wird
            // (z.B. würde ein 'A' sonst ein Signalton erzeugen oder ein Feld füllen)
            return nil
        }
    }

    func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }

    // MARK: - Private

    @State private var isRecording = false
    @State private var monitor: Any?
}

// MARK: - ScrollSettingsView

/// Hack um an das NSWindow für den LocalMonitor zu kommen (optional, für MVP gehts auch ohne)
struct ScrollSettingsView: View {
    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section {
                // MacOS: Scroll down is what you expect to be up. It drags the content down to scroll up...
                KeyRecorder(action: .scrollDown, label: "Scroll Up")
                KeyRecorder(action: .scrollUp, label: "Scroll Down")
                KeyRecorder(action: .scrollLeft, label: "Scroll Left")
                KeyRecorder(action: .scrollRight, label: "Scroll Right")

                Text(
                    "Scroll Up = Scrollbar nach oben (Inhalt nach unten). Taste gedrückt halten für kontinuierliches Scrollen."
                )
                .font(.caption)
                .foregroundColor(.secondary)
            } header: {
                Text("Scroll Keys")
            }

            Section {
                HStack {
                    Text("Base Speed")
                        .frame(width: 120, alignment: .leading)

                    Slider(value: $settings.scrollSpeed, in: 1...20, step: 1)
                        .accessibilityLabel("Scroll Base Speed")

                    Text("\(Int(settings.scrollSpeed))")
                        .frame(width: 40, alignment: .trailing)
                        .foregroundColor(.secondary)
                }

                Text("Higher values scroll faster per tick. Default: 5")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text("Scroll Speed")
            }

            Section {
                Toggle("Enable Acceleration", isOn: $settings.scrollAcceleration)
                    .accessibilityLabel("Enable Scroll Acceleration")

                if settings.scrollAcceleration {
                    HStack {
                        Text("Max Multiplier")
                            .frame(width: 120, alignment: .leading)

                        Slider(value: $settings.scrollAccelerationMax, in: 1.0...5.0, step: 0.5)
                            .accessibilityLabel("Scroll Max Multiplier")

                        Text(String(format: "%.1fx", settings.scrollAccelerationMax))
                            .frame(width: 40, alignment: .trailing)
                            .foregroundColor(.secondary)
                    }

                    Text(
                        "Hold scroll key for 0.3s+ to accelerate up to \(String(format: "%.1fx", settings.scrollAccelerationMax)) speed."
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            } header: {
                Text("Acceleration")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Tap scroll key briefly → base speed", systemImage: "1.circle")
                    Label("Hold scroll key → ramps from 1x to max over 2s", systemImage: "2.circle")
                    Label("Release key → resets acceleration", systemImage: "3.circle")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            } header: {
                Text("How It Works")
            }
        }
        .formStyle(.grouped)
    }
}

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

// MARK: - HintKeyboardPickerView

struct HintKeyboardPickerView: View {
    // MARK: - Internal

    @Binding var characters: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(layoutRows.enumerated()), id: \.offset) { idx, row in
                HStack(spacing: 4) {
                    // Physical stagger: each row shifts right by ~half a key unit
                    Spacer().frame(width: CGFloat(idx) * 15)
                    ForEach(row) { key in
                        let active = characters.contains(key.value)
                        Button { toggle(key.value) } label: {
                            Text(key.display)
                                .font(.system(size: 12, weight: active ? .semibold : .regular, design: .monospaced))
                                .frame(width: 26, height: 24)
                                .foregroundColor(active ? .white : .secondary)
                                .background(
                                    active
                                        ? Color.accentColor.opacity(0.85)
                                        : Color.secondary.opacity(0.12)
                                )
                                .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                        .help(active ? "Remove \(key.display)" : "Add \(key.display)")
                    }
                    Spacer()
                }
            }
            Text(characters.isEmpty ? "No characters selected" : characters)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
                .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Private

    private struct KeyInfo: Identifiable {
        let id: UInt16 // virtual key code
        let display: String // shown on key (uppercased)
        let value: String // stored in hintCharacters (lowercased)
    }

    /// Hardware key-code rows — physical position, layout-independent
    private let rowKeyCodes: [[UInt16]] = [
        [12, 13, 14, 15, 17, 16, 32, 34, 31, 35], // top letter row
        [0, 1, 2, 3, 5, 4, 38, 40, 37], // home row
        [6, 7, 8, 9, 11, 45, 46], // bottom letter row
    ]

    private var layoutRows: [[KeyInfo]] {
        rowKeyCodes.map { codes in
            codes.compactMap { code in
                let char = unicodeChar(for: code)
                guard !char.isEmpty, !char.unicodeScalars.contains(where: \.properties.isWhitespace) else {
                    return nil
                }
                return KeyInfo(id: code, display: char.uppercased(), value: char.lowercased())
            }
        }
    }

    private func toggle(_ value: String) {
        if characters.contains(value) {
            characters = characters.filter { String($0) != value }
        } else {
            characters += value
        }
    }

    /// Translates a virtual key code to the character it produces in the current keyboard layout.
    private func unicodeChar(for keyCode: UInt16) -> String {
        let source =
            TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
                ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        guard let dataRef = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else {
            return ""
        }

        let layoutData = Unmanaged<CFData>.fromOpaque(dataRef).takeUnretainedValue() as Data
        return layoutData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) -> String in
            guard let base = ptr.baseAddress else {
                return ""
            }
            let layout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            var deadKeyState: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown),
                0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState, 4, &length, &chars
            )
            guard status == noErr, length > 0 else {
                return ""
            }
            return String(chars[..<length].compactMap { Unicode.Scalar($0).map(Character.init) })
        }
    }
}

// MARK: - WindowAccessor

struct WindowAccessor: NSViewRepresentable {
    var callback: (NSWindow) -> Void

    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window {
            callback(window)
        } }
        return view
    }

    func updateNSView(_: NSView, context _: Context) {}
}
