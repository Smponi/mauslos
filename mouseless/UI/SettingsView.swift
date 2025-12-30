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
