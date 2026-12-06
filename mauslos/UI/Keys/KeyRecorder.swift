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
        LabeledContent {
            HStack(spacing: 6) {
                ForEach(keys, id: \.self) { keyCode in
                    BoundKeyChip(
                        label: KeyCodeHelper.character(for: keyCode, in: layoutMonitor.layout),
                        warning: warning(for: keyCode)
                    ) {
                        store.removeKey(keyCode)
                    }
                }
                addButton
                resetButton
            }
        } label: {
            Text(label)
            if let warning = keys.lazy.compactMap(warning(for:)).first {
                Label(warning.message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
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
            Button(String(localized: "Replace")) {
                if let pendingConflict {
                    store.assignKey(pendingConflict.keyCode, to: action)
                }
                pendingConflict = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) {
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
            Button(String(localized: "Restore Default")) {
                store.resetKeybindings(for: action)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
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

    @Environment(SettingsStore.self) private var store
    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared
    @ObservedObject private var recorder = KeyRecordingCoordinator.shared
    @State private var pendingConflict: PendingConflict?
    @State private var confirmingReset = false

    private var keys: [UInt16] {
        store.keys(for: action)
    }

    private var isRecording: Bool {
        recorder.recordingAction == action
    }

    private var conflictTitle: String {
        guard let pendingConflict else {
            return ""
        }
        let key = KeyCodeHelper.character(for: pendingConflict.keyCode, in: layoutMonitor.layout)
        return String(
            localized: "“\(key)” is assigned to “\(pendingConflict.owner.localizedName)”. Use it for “\(label)”?"
        )
    }

    private var resetTitle: String {
        let taken = store.resetConflicts(for: action)
            .sorted { $0.key < $1.key }
            .map { "\(KeyCodeHelper.character(for: $0.key, in: layoutMonitor.layout)) (\($0.value.localizedName))" }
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
        .buttonStyle(KeyRecorderButtonStyle(isActive: isRecording))
        .help(keys.isEmpty ? String(localized: "Add a key") : String(localized: "Add another key"))
        .accessibilityLabel(isRecording
            ? String(localized: "Recording key for \(label). Press Escape to cancel.")
            : String(localized: "Add key for \(label)"))
    }

    @ViewBuilder private var resetButton: some View {
        if !store.isDefault(action) {
            Button {
                if store.resetConflicts(for: action).isEmpty {
                    store.resetKeybindings(for: action)
                } else {
                    confirmingReset = true
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Restore default keys"))
            .accessibilityLabel(String(localized: "Restore default keys for \(label)"))
        }
    }

    private func warning(for keyCode: UInt16) -> KeyBindingWarning? {
        KeyBindingAdvisor.warning(for: keyCode, activation: store.activationModifiers, layout: layoutMonitor.layout)
    }

    private func record(_ keyCode: UInt16) {
        if let owner = store.conflict(assigning: keyCode, to: action) {
            pendingConflict = PendingConflict(keyCode: keyCode, owner: owner)
        } else {
            store.assignKey(keyCode, to: action)
        }
    }
}

// MARK: - KeyRecorderButtonStyle

/// Drawn in SwiftUI instead of an AppKit bordered button: the Keys page has one per action, and each `NSButton`
/// adds about a millisecond to building the page.
private struct KeyRecorderButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(minWidth: 22, minHeight: 22)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.secondary))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - BoundKeyChip

/// A bound key drawn as a key cap, with a remove button.
private struct BoundKeyChip: View {
    let label: String
    let warning: KeyBindingWarning?
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if warning != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(label)
                .font(.system(.body, design: .rounded).weight(.medium))
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Remove \(label)"))
        }
        .frame(minWidth: 26)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.background, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
        .shadow(color: .primary.opacity(0.12), radius: 0, y: 1)
        .help(warning?.message ?? "")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

// MARK: - MouseAction + localizedName

extension MouseAction {
    /// User-facing name in Settings and dialogs.
    var localizedName: String {
        switch self {
        case .moveUp: String(localized: "Move Up")
        case .moveDown: String(localized: "Move Down")
        case .moveLeft: String(localized: "Move Left")
        case .moveRight: String(localized: "Move Right")
        case .click: String(localized: "Click")
        case .rightClick: String(localized: "Right Click")
        case .doubleClick: String(localized: "Double Click")
        // Scroll Mode semantics: `.scrollDown` moves content toward the top (docs/architecture/scroll-mode.md). Names
        // match the Keys page.
        case .scrollUp: String(localized: "Scroll Down")
        case .scrollDown: String(localized: "Scroll Up")
        case .scrollLeft: String(localized: "Scroll Left")
        case .scrollRight: String(localized: "Scroll Right")
        case .dragToggle: String(localized: "Toggle Drag")
        case .hintMode: String(localized: "Hint Mode")
        case .gridMode: String(localized: "Grid Mode")
        case .actionMode: String(localized: "Action Palette")
        case .scrollMode: String(localized: "Scroll Mode")
        case .hintModeDrag: String(localized: "Hint Mode (Drag)")
        case .gridModeDrag: String(localized: "Grid Mode (Drag)")
        }
    }
}
