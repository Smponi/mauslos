import SwiftUI

// MARK: - PointerSettingsSection

/// Keyboard pointer speed and acceleration (ADR 0009). Speed reads as Slow…Fast, not as a number: the ramp makes
/// any single figure misleading.
struct PointerSettingsSection: View {
    // MARK: - Internal

    @ObservedObject var settings: UserSettings

    var body: some View {
        Section("Pointer") {
            Slider(value: $settings.pointerSpeed, in: PointerSpeed.range) {
                Text("Pointer Speed")
            } minimumValueLabel: {
                Text("Slow")
            } maximumValueLabel: {
                Text("Fast")
            }
            .accessibilityLabel("Pointer Speed")

            Toggle("Acceleration", isOn: $settings.pointerAcceleration)
                .accessibilityLabel("Acceleration")

            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Private

    private var caption: LocalizedStringKey {
        settings.pointerAcceleration
            ? "Starts slow for precision and speeds up the longer you hold a movement key. Add ⇧ while moving for fine control."
            : "Moves at a constant speed. Add ⇧ while moving for fine control."
    }
}
