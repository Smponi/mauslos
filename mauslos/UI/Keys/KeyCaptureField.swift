import AppKit
import SwiftUI

// MARK: - KeyCaptureField

/// A field that captures a single key press for keybinding configuration
struct KeyCaptureField: View {
    // MARK: - Internal

    let label: String

    @Binding var keyCode: UInt16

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

    // MARK: - Private

    @State private var isCapturing = false
}

// MARK: - KeyCaptureView

/// NSViewRepresentable that captures keyboard events
struct KeyCaptureView: NSViewRepresentable {
    @Binding var isCapturing: Bool
    @Binding var keyCode: UInt16

    func makeNSView(context _: Context) -> KeyCaptureNSView {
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

    func updateNSView(_ nsView: KeyCaptureNSView, context _: Context) {
        if isCapturing {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }
}

// MARK: - KeyCaptureNSView

/// Custom NSView that receives key events
final class KeyCaptureNSView: NSView {
    override var acceptsFirstResponder: Bool {
        true
    }

    var onKeyPressed: ((UInt16) -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // Escape cancels
        if event.keyCode == 0x35 {
            onCancel?()
            return
        }

        // Ignore modifier-only keys
        let modifierKeyCodes: Set<UInt16> = [
            0x37, 0x38, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, // Cmd, Shift, Option, Control (L/R)
        ]
        if modifierKeyCodes.contains(event.keyCode) {
            return
        }

        onKeyPressed?(event.keyCode)
    }
}

// MARK: - LeaderSequenceEditorRow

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

// MARK: - AddLeaderSequenceView

/// View for adding a new leader sequence
struct AddLeaderSequenceView: View {
    // MARK: - Internal

    @ObservedObject var settings = UserSettings.shared
    @Binding var isPresented: Bool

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
                    guard !capturedKeys.isEmpty else {
                        return
                    }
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

    // MARK: - Private

    @State private var capturedKeys: [UInt16] = []
    @State private var selectedAction: VIMAction = .click
    @State private var isCapturing = false
}

// MARK: - SequenceCaptureView

/// NSViewRepresentable for capturing a sequence of keys
struct SequenceCaptureView: NSViewRepresentable {
    @Binding var isCapturing: Bool
    @Binding var keys: [UInt16]

    func makeNSView(context _: Context) -> SequenceCaptureNSView {
        let view = SequenceCaptureNSView()
        view.onKeyPressed = { code in
            if keys.count < 4 { // Max 4 keys in sequence
                keys.append(code)
            }
        }
        return view
    }

    func updateNSView(_ nsView: SequenceCaptureNSView, context _: Context) {
        if isCapturing {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }
}

// MARK: - SequenceCaptureNSView

/// NSView for sequence capture
final class SequenceCaptureNSView: NSView {
    override var acceptsFirstResponder: Bool {
        true
    }

    var onKeyPressed: ((UInt16) -> Void)?

    override func keyDown(with event: NSEvent) {
        // Ignore modifier-only keys
        let modifierKeyCodes: Set<UInt16> = [
            0x37, 0x38, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F,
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
        case .hintMode: "Hint Mode"
        case .gridMode: "Grid Mode"
        case .actionMode: "Action Mode"
        case .hintModeDrag: "Hint Mode (Drag)"
        case .gridModeDrag: "Grid Mode (Drag)"
        case .click: "Click"
        case .rightClick: "Right Click"
        case .doubleClick: "Double Click"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case .scrollLeft: "Scroll Left"
        case .scrollRight: "Scroll Right"
        case .dragToggle: "Drag Toggle"
        case .scrollMode: "Scroll Mode"
        case .enterInsert: "Enter Insert Mode"
        }
    }
}
