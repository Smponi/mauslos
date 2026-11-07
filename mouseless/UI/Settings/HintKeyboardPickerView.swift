import SwiftUI

// MARK: - HintKeyboardPickerView

/// The three letter rows of the current layout as toggleable key caps. Labels come from the cached
/// `KeyboardLayout` snapshot (one `UCKeyTranslate` per key per layout, not per render).
struct HintKeyboardPickerView: View {
    // MARK: - Internal

    @Binding var characters: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 5) {
                    // Physical stagger: each row shifts right by about half a key.
                    Spacer().frame(width: CGFloat(index) * 15)
                    ForEach(row) { key in
                        PickerKey(key: key.display, isSelected: characters.contains(key.value)) {
                            toggle(key.value)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            Text(characters.isEmpty ? String(localized: "No keys selected — hints need at least two.") : characters)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(characters.count < 2 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .padding(.top, 4)
                .accessibilityLabel(Text("Selected: \(characters)"))
        }
        .padding(.vertical, 4)
    }

    // MARK: - Private

    private struct KeyInfo: Identifiable {
        let id: UInt16
        let display: String
        let value: String
    }

    /// Hardware key-code rows: physical positions, labels from the layout.
    private static let rowKeyCodes: [[UInt16]] = [
        [12, 13, 14, 15, 17, 16, 32, 34, 31, 35],
        [0, 1, 2, 3, 5, 4, 38, 40, 37],
        [6, 7, 8, 9, 11, 45, 46],
    ]

    @ObservedObject private var layoutMonitor = KeyboardLayoutMonitor.shared

    private var rows: [[KeyInfo]] {
        let layout = layoutMonitor.layout
        return Self.rowKeyCodes.map { codes in
            codes.compactMap { code in
                guard let label = layout?.label(for: code), label.count == 1 else {
                    return nil
                }
                return KeyInfo(id: code, display: label, value: label.lowercased())
            }
        }
    }

    private func toggle(_ value: String) {
        if characters.contains(value) {
            characters = characters.filter { String($0) != value }
        } else {
            characters += value
        }
    }
}

// MARK: - PickerKey

private struct PickerKey: View {
    let key: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(key)
                .font(.system(.body, design: .rounded).weight(isSelected ? .semibold : .regular))
                .frame(width: 28, height: 26)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .background(
                    isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.background),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isSelected ? AnyShapeStyle(.clear) : AnyShapeStyle(.separator))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? Text("Removes it from hint labels") : Text("Adds it to hint labels"))
    }
}
