import SwiftUI
import AppKit

/// A field that captures a single key press for keybinding configuration
struct KeyCaptureField: View {
    let label: String
    @Binding var keyCode: UInt16
    @State private var isCapturing = false

    var body: some View {
        HStack {
            Text(label)
            Spacer()

            Button {
                isCapturing = true
            } label: {
                Text(isCapturing ? "Press a key..." : KeyCodeHelper.character(for: keyCode))
                    .font(.system(.body, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .frame(minWidth: 80)
                    .background(isCapturing ? Color.orange.opacity(0.3) : Color.accentColor.opacity(0.15))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .background(
                KeyCaptureView(isCapturing: $isCapturing, keyCode: $keyCode)
            )
        }
    }
}

/// NSViewRepresentable that captures keyboard events
struct KeyCaptureView: NSViewRepresentable {
    @Binding var isCapturing: Bool
    @Binding var keyCode: UInt16

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.onKeyPressed = { code in
            keyCode = code
            isCapturing = false
        }
        view.onCancel = {
            isCapturing = false
        }
        return view
    }

    func updateNSView(_ nsView: KeyCaptureNSView, context: Context) {
        if isCapturing {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }
}

/// Custom NSView that receives key events
final class KeyCaptureNSView: NSView {
    var onKeyPressed: ((UInt16) -> Void)?
    var onCancel: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        // Escape cancels
        if event.keyCode == 0x35 {
            onCancel?()
            return
        }

        // Ignore modifier-only keys
        let modifierKeyCodes: Set<UInt16> = [
            0x37, 0x38, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F  // Cmd, Shift, Option, Control (L/R)
        ]
        if modifierKeyCodes.contains(event.keyCode) {
            return
        }

        onKeyPressed?(event.keyCode)
    }
}

// MARK: - Leader Sequence Editor

/// Row displaying and editing a single leader sequence
struct LeaderSequenceEditorRow: View {
    let action: LeaderAction
    let vimAction: VIMAction
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Key sequence display
            HStack(spacing: 4) {
                ForEach(action.keys.indices, id: \.self) { index in
                    Text(KeyCodeHelper.character(for: action.keys[index]))
                        .font(.system(.body, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .cornerRadius(4)
                }
            }

            Image(systemName: "arrow.right")
                .foregroundColor(.secondary)
                .font(.caption)

            Text(vimAction.displayName)
                .foregroundColor(.secondary)

            Spacer()

            Button {
                onDelete()
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .foregroundColor(.red)
        }
        .padding(.vertical, 2)
    }
}

/// View for adding a new leader sequence
struct AddLeaderSequenceView: View {
    @ObservedObject var settings = UserSettings.shared
    @Binding var isPresented: Bool

    @State private var capturedKeys: [UInt16] = []
    @State private var selectedAction: VIMAction = .click
    @State private var isCapturing = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Add Leader Sequence")
                .font(.headline)

            // Keys capture
            HStack {
                Text("Keys:")
                Spacer()

                if capturedKeys.isEmpty {
                    Text("None")
                        .foregroundColor(.secondary)
                } else {
                    HStack(spacing: 4) {
                        ForEach(capturedKeys.indices, id: \.self) { index in
                            Text(KeyCodeHelper.character(for: capturedKeys[index]))
                                .font(.system(.body, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15))
                                .cornerRadius(4)
                        }
                    }
                }

                Button(isCapturing ? "Done" : "Capture") {
                    if isCapturing {
                        isCapturing = false
                    } else {
                        capturedKeys = []
                        isCapturing = true
                    }
                }
                .buttonStyle(.bordered)
            }
            .background(
                SequenceCaptureView(
                    isCapturing: $isCapturing,
                    keys: $capturedKeys
                )
            )

            // Action picker
            Picker("Action:", selection: $selectedAction) {
                ForEach(VIMAction.allCases, id: \.self) { action in
                    Text(action.displayName).tag(action)
                }
            }

            HStack {
                Button("Cancel") {
                    isPresented = false
                }
                .buttonStyle(.bordered)

                Button("Add") {
                    guard !capturedKeys.isEmpty else { return }
                    settings.addVIMLeaderSequence(
                        LeaderAction(keys: capturedKeys),
                        vimAction: selectedAction
                    )
                    isPresented = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(capturedKeys.isEmpty)
            }
        }
        .padding()
        .frame(width: 300)
    }
}

/// NSViewRepresentable for capturing a sequence of keys
struct SequenceCaptureView: NSViewRepresentable {
    @Binding var isCapturing: Bool
    @Binding var keys: [UInt16]

    func makeNSView(context: Context) -> SequenceCaptureNSView {
        let view = SequenceCaptureNSView()
        view.onKeyPressed = { code in
            if keys.count < 4 {  // Max 4 keys in sequence
                keys.append(code)
            }
        }
        return view
    }

    func updateNSView(_ nsView: SequenceCaptureNSView, context: Context) {
        if isCapturing {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }
}

/// NSView for sequence capture
final class SequenceCaptureNSView: NSView {
    var onKeyPressed: ((UInt16) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        // Ignore modifier-only keys
        let modifierKeyCodes: Set<UInt16> = [
            0x37, 0x38, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F
        ]
        if modifierKeyCodes.contains(event.keyCode) {
            return
        }

        // Escape doesn't get added
        if event.keyCode == 0x35 {
            return
        }

        onKeyPressed?(event.keyCode)
    }
}

// MARK: - VIMAction Display Name

extension VIMAction {
    var displayName: String {
        switch self {
        case .hintMode: return "Hint Mode"
        case .gridMode: return "Grid Mode"
        case .actionMode: return "Action Mode"
        case .hintModeDrag: return "Hint Mode (Drag)"
        case .gridModeDrag: return "Grid Mode (Drag)"
        case .click: return "Click"
        case .rightClick: return "Right Click"
        case .doubleClick: return "Double Click"
        case .scrollUp: return "Scroll Up"
        case .scrollDown: return "Scroll Down"
        case .scrollLeft: return "Scroll Left"
        case .scrollRight: return "Scroll Right"
        case .dragToggle: return "Drag Toggle"
        case .enterInsert: return "Enter Insert Mode"
        }
    }
}

