import SwiftUI

// MARK: - KeybindingsSettingsView

struct KeybindingsSettingsView: View {
    // MARK: - Internal

    var body: some View {
        Form {
            Section {
                Text(activationHint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Movement") {
                KeyRecorder(action: .moveUp, label: "Up")
                KeyRecorder(action: .moveDown, label: "Down")
                KeyRecorder(action: .moveLeft, label: "Left")
                KeyRecorder(action: .moveRight, label: "Right")
            }
            Section("Actions") {
                KeyRecorder(action: .click, label: "Click")
                KeyRecorder(action: .rightClick, label: "Right Click")
                KeyRecorder(action: .doubleClick, label: "Double Click")
                KeyRecorder(action: .dragToggle, label: "Toggle Drag")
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
            Section {
                Button("Restore All Default Keys…") {
                    confirmingResetAll = true
                }
                .disabled(settings.keyMapping == UserSettings.defaultKeyMapping)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Restore all key bindings to their defaults?",
            isPresented: $confirmingResetAll,
            titleVisibility: .visible
        ) {
            Button("Restore Defaults", role: .destructive) {
                settings.resetAllKeybindings()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your custom keys will be removed.")
        }
    }

    // MARK: - Private

    @ObservedObject private var settings = UserSettings.shared
    @State private var confirmingResetAll = false

    private var activationHint: String {
        let activation = settings.activationModifiers
        let symbols = activation.displaySymbols
        switch activation.side {
        case .either:
            return String(
                localized: "Hold \(symbols) and press a key. A key can have several bindings; each key belongs to one action."
            )
        case .left,
             .right:
            let other = activation.side == .right ? String(localized: "left") : String(localized: "right")
            return String(localized: """
            Hold \(symbols) and press a key. The \(other) \(activation.displayKeys.map(\.symbol).joined()) keeps \
            typing characters such as € and @ and works in app shortcuts.
            """)
        }
    }
}
