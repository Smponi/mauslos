import AppKit
import SwiftUI

// MARK: - ActivationShortcutRecorder

struct ActivationShortcutRecorder: View {
    // MARK: - Internal

    let title: String

    @Binding var selection: ActivationModifierSet

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)

            Button(action: toggleRecording) {
                recorderLabel
            }
            .buttonStyle(.plain)

            Text(helperText)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .onDisappear {
            stopRecording()
        }
        .sheet(isPresented: $showingConfirmation) {
            confirmationSheet
        }
    }

    // MARK: - Private

    @State private var isRecording = false
    @State private var previewSelection = ActivationModifierSet(rawValue: 0)
    @State private var pendingSelection = ActivationModifierSet(rawValue: 0)
    @State private var strongestSelection = ActivationModifierSet(rawValue: 0)
    @State private var showingConfirmation = false
    @State private var monitors: [Any] = []

    private var currentDisplaySelection: ActivationModifierSet {
        isRecording ? previewSelection : selection
    }

    private var helperText: String {
        if isRecording {
            return "Hold your modifiers together, then release. We'll ask once before saving."
        }
        return String(localized: "A single key remembers its side (right ⌥). Combinations work with either side.")
    }

    private var recorderBackground: some ShapeStyle {
        if isRecording {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.accentColor.opacity(0.22),
                        Color.accentColor.opacity(0.08),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        return AnyShapeStyle(Color.secondary.opacity(0.12))
    }

    private var recorderBorder: Color {
        isRecording ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.2)
    }

    private var pillBackgroundColor: Color {
        isRecording ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12)
    }

    private var recorderLabel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                recorderKeysView

                Spacer(minLength: 0)

                statusBadge
            }

            HStack(spacing: 8) {
                Text(isRecording ? "Release to review" : "Current")
                    .font(.caption.weight(.medium))
                    .foregroundColor(.secondary)

                Text(currentDisplaySelection.descriptiveLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(currentDisplaySelection.isEmpty ? .secondary : .primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(recorderBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(recorderBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var recorderKeysView: some View {
        if currentDisplaySelection.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(isRecording ? "Press your modifiers" : "Click to record")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(.primary)

                Text(isRecording ? "Keep them held together for the combo." :
                    "We'll capture the full combo and confirm it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else {
            HStack(spacing: 10) {
                ForEach(currentDisplaySelection.displayKeys, id: \.id) { key in
                    modifierKeyPill(for: key, side: currentDisplaySelection.side)
                }
            }
        }
    }

    private var statusBadge: some View {
        Text(isRecording ? "Recording" : "Edit")
            .font(.caption.weight(.semibold))
            .foregroundColor(isRecording ? Color.accentColor : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.1))
            )
    }

    private var confirmationSheet: some View {
        VStack(spacing: 18) {
            Text("Use This Activation Shortcut?")
                .font(.title3.weight(.semibold))

            HStack(spacing: 10) {
                ForEach(pendingSelection.displayKeys, id: \.id) { key in
                    modifierKeyPill(for: key, side: pendingSelection.side)
                }
            }

            Text(pendingSelection.descriptiveLabel)
                .font(.body)
                .foregroundColor(.secondary)

            Text("Only exactly these keys will activate Mouseless.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack(spacing: 12) {
                Button("Cancel") {
                    pendingSelection = ActivationModifierSet(rawValue: 0)
                    showingConfirmation = false
                }
                .buttonStyle(.bordered)

                Button("Use Shortcut") {
                    selection = pendingSelection
                    pendingSelection = ActivationModifierSet(rawValue: 0)
                    showingConfirmation = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 360)
        .presentationCompactAdaptation(.sheet)
    }

    private func modifierKeyPill(for key: ModifierKey, side: ModifierSide) -> some View {
        VStack(spacing: 4) {
            Text(key.symbol)
                .font(.system(size: 20, weight: .bold, design: .rounded))

            Text(pillCaption(for: key, side: side))
                .font(.caption2.weight(.medium))
        }
        .frame(minWidth: 72)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(pillBackgroundColor)
        )
    }

    private func pillCaption(for key: ModifierKey, side: ModifierSide) -> String {
        switch side {
        case .either: key.name
        case .left: String(localized: "Left \(key.name)")
        case .right: String(localized: "Right \(key.name)")
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        previewSelection = selection.isEmpty ? ActivationModifierSet(rawValue: 0) : selection
        strongestSelection = ActivationModifierSet(rawValue: 0)
        pendingSelection = ActivationModifierSet(rawValue: 0)

        let flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handleFlagsChanged(event)
        }
        let keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKeyDown(event)
        }

        if let flagsMonitor {
            monitors.append(flagsMonitor)
        }
        if let keyMonitor {
            monitors.append(keyMonitor)
        }
    }

    private func stopRecording() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
        isRecording = false
        previewSelection = selection
        strongestSelection = ActivationModifierSet(rawValue: 0)
    }

    private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
        let newSelection = activationSelection(from: event.modifierFlags)

        if newSelection.isEmpty {
            if !strongestSelection.isEmpty {
                pendingSelection = strongestSelection.sanitized
                stopRecording()
                showingConfirmation = true
            }
            return nil
        }

        if newSelection.count <= ActivationModifierSet.maximumKeyCount, newSelection.count >= strongestSelection.count {
            strongestSelection = newSelection
        }

        if newSelection.count <= ActivationModifierSet.maximumKeyCount {
            previewSelection = newSelection
        }

        return nil
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        if event.keyCode == 0x35 {
            stopRecording()
            return nil
        }
        return nil
    }
}

private func activationSelection(from flags: NSEvent.ModifierFlags) -> ActivationModifierSet {
    ActivationModifierSet.recorded(fromRawFlags: UInt64(flags.rawValue))
}
