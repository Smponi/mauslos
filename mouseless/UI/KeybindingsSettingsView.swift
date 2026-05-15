import AppKit
import SwiftUI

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
