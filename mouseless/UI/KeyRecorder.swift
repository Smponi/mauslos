import AppKit
import Combine
import SwiftUI

// MARK: - KeyRecordingCoordinator

/// At most one key recorder listens at a time; starting another ends the previous one.
@MainActor
final class KeyRecordingCoordinator: ObservableObject {
    // MARK: - Internal

    static let shared = KeyRecordingCoordinator()

    @Published private(set) var recordingAction: MouseAction?

    func start(for action: MouseAction, onKey: @escaping (UInt16) -> Void) {
        stop()
        recordingAction = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else {
                return event
            }
            let keyCode = event.keyCode
            stop()
            if keyCode != 0x35 { // Esc cancels
                onKey(keyCode)
            }
            return nil // never type the recorded key into a field
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        recordingAction = nil
    }

    // MARK: - Private

    private var monitor: Any?
}

// MARK: - KeyRecorder

/// One action's bindings: key caps (removable), add button, layout warnings, conflict and reset confirmation.
struct KeyRecorder: View {
    // MARK: - Internal

    let action: MouseAction
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(label)
                Spacer()
                ForEach(keys, id: \.self) { keyCode in
                    BoundKeyChip(
                        label: KeyCodeHelper.character(for: keyCode, in: layoutMonitor.layout),
                        warning: warning(for: keyCode)
                    ) {
                        settings.removeKey(keyCode)
                    }
                }
                addButton
                resetButton
            }
            if let warning = keys.lazy.compactMap(warning(for:)).first {
                Label(warning.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .confirmationDialog(
            conflictTitle,
            isPresented: Binding(get: { pendingConflict != nil }, set: {
                if !$0 {
                    pendingConflict = nil
                }
            }),
            titleVisibility: .visible
        ) {
            Button("Replace") {
                if let pendingConflict {
                    settings.assignKey(pendingConflict.keyCode, to: action)
                }
                pendingConflict = nil
            }
            Button("Cancel", role: .cancel) {
                pendingConflict = nil
            }
        } message: {
            Text("Replacing keeps the other keys of both actions.")
        }
        .confirmationDialog(
            resetTitle,
            isPresented: $confirmingReset,
            titleVisibility: .visible
        ) {
            Button("Restore Default") {
                settings.resetKeybindings(for: action)
            }
            Button("Cancel", role: .cancel) {}
        }
        .onDisappear {
            if isRecording {
                recorder.stop()
            }
        }
    }

    // MARK: - Private

    private struct PendingConflict {
        let keyCode: UInt16
        let owner: MouseAction
    }

    @ObservedObject private var settings = UserSettings.shared
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared
    @ObservedObject private var recorder = KeyRecordingCoordinator.shared
    @State private var pendingConflict: PendingConflict?
    @State private var confirmingReset = false

    private var keys: [UInt16] {
        settings.keys(for: action)
    }

    private var isRecording: Bool {
        recorder.recordingAction == action
    }

    private var isDefault: Bool {
        KeyMapEditor.isDefault(action, in: settings.keyMapping, defaults: UserSettings.defaultKeyMapping)
    }

    private var resetConflicts: [UInt16: MouseAction] {
        KeyMapEditor.resetConflicts(for: action, in: settings.keyMapping, defaults: UserSettings.defaultKeyMapping)
    }

    private var conflictTitle: String {
        guard let pendingConflict else {
            return ""
        }
        let key = KeyCodeHelper.character(for: pendingConflict.keyCode, in: layoutMonitor.layout)
        return String(localized: "“\(key)” is assigned to “\(pendingConflict.owner.label)”. Use it for “\(label)”?")
    }

    private var resetTitle: String {
        let taken = resetConflicts
            .sorted { $0.key < $1.key }
            .map { "\(KeyCodeHelper.character(for: $0.key, in: layoutMonitor.layout)) (\($0.value.label))" }
            .joined(separator: ", ")
        return String(localized: "Restoring the default also takes \(taken).")
    }

    private var addButton: some View {
        Button {
            if isRecording {
                recorder.stop()
            } else {
                recorder.start(for: action, onKey: record)
            }
        } label: {
            if isRecording {
                Text("Press a key…")
            } else {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .accentColor : nil)
        .help(keys.isEmpty ? "Add a key" : "Add another key")
        .accessibilityLabel(isRecording ? "Recording key for \(label). Press Escape to cancel." :
            "Add key for \(label)")
    }

    @ViewBuilder private var resetButton: some View {
        if !isDefault {
            Button {
                if resetConflicts.isEmpty {
                    settings.resetKeybindings(for: action)
                } else {
                    confirmingReset = true
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .help("Restore default keys")
            .accessibilityLabel("Restore default keys for \(label)")
        }
    }

    private func warning(for keyCode: UInt16) -> KeyBindingWarning? {
        KeyBindingAdvisor.warning(for: keyCode, activation: settings.activationModifiers, layout: layoutMonitor.layout)
    }

    private func record(_ keyCode: UInt16) {
        if let owner = KeyMapEditor.conflict(assigning: keyCode, to: action, in: settings.keyMapping) {
            pendingConflict = PendingConflict(keyCode: keyCode, owner: owner)
        } else {
            settings.assignKey(keyCode, to: action)
        }
    }
}

// MARK: - BoundKeyChip

private struct BoundKeyChip: View {
    let label: String
    let warning: KeyBindingWarning?
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            if warning != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .imageScale(.small)
            }
            Text(label)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(label)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .help(warning?.message ?? "")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
