import SwiftUI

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
