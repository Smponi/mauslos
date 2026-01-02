//
//  SettingsView.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gear") }
            KeybindingsSettingsView()
                .tabItem { Label("Controls", systemImage: "keyboard") }
            GridSettingsView()
                .tabItem{Label("Grid",systemImage: "square.grid.3x3")}
        }
        .frame(width: 500, height: 450)
        .padding()
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var settings = UserSettings.shared
    
    var body: some View {
        Form {
            Section("Activation") {
                            Picker("Modifier Key", selection: $settings.selectedModifierRaw) {
                                ForEach(ModifierKey.allCases) { mod in
                                    Text(mod.label).tag(mod.rawValue)
                                }
                            }
                            Text("Hold this key to enable Mouseless commands.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
            Section("Cursor") {
                Slider(value: $settings.cursorSpeed, in: 5...50) {
                    Text("Speed")
                }
            }
            
            Section("Hint Mode") {
                TextField("Characters", text: $settings.hintCharacters)
                    .font(.monospaced(.body)())

                // NEU: Depth Setting
                VStack(alignment: .leading) {
                    HStack {
                        Text("Scan Depth: \(settings.hintScanningDepth)")
                        Spacer()
                        Stepper("", value: $settings.hintScanningDepth, in: 5...50)
                    }

                    Text("Higher values find deeper nested elements but increase CPU usage and scan time significantly. Default is 15.")
                        .font(.caption)
                        .foregroundColor(settings.hintScanningDepth > 20 ? .orange : .secondary)
                }
            }

            Section("Developer") {
                Toggle("Enable Debug Logging", isOn: $settings.loggingEnabled)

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
}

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
            }
        }
        .formStyle(.grouped)
    }
}

struct KeyRecorder: View {
    let action: MouseAction
    let label: String
    @ObservedObject var settings = UserSettings.shared
    @State private var isRecording = false
    @State private var monitor: Any?
    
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
           if let monitor = monitor {
               NSEvent.removeMonitor(monitor)
               self.monitor = nil
           }
           isRecording = false
       }}

// Hack um an das NSWindow für den LocalMonitor zu kommen (optional, für MVP gehts auch ohne)
struct WindowAccessor: NSViewRepresentable {
    var callback: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { callback(window) } }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
