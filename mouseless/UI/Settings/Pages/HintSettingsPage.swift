import AppKit
import SwiftUI

// MARK: - HintSettingsPage

struct HintSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.hints, isOn: $store.hintModeEnabled) {
            Section {
                HintBadgePreview(characters: store.hintCharacters, scale: store.hintLabelScale)

                LabeledContent {
                    HStack {
                        Slider(value: $store.hintLabelScale, in: 0.6...1.2, step: 0.05) {
                            Text(SettingID.hintSize.title)
                        }
                        .labelsHidden()
                        .frame(minWidth: 160, maxWidth: 240)
                        ValueLabel(text: percent)
                    }
                } label: {
                    Text(SettingID.hintSize.title)
                }
                .setting(.hintSize)
                .accessibilityValue(percent)
            } footer: {
                Text("The size also applies to labels in the Action Palette and Scroll Mode.")
            }

            Section {
                HintKeyboardPickerView(characters: $store.hintCharacters)
                    .setting(.hintCharacters)
            } header: {
                Text(SettingID.hintCharacters.title)
            } footer: {
                Text("""
                Labels are built from these keys, shortest first. Home-row keys are fastest to type; more keys \
                mean shorter labels.
                """)
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store

    private var percent: String {
        "\(Int((store.hintLabelScale * 100).rounded())) %"
    }
}

// MARK: - HintBadgePreview

/// Real hint badges (`HintBadgeDrawing`, the overlay's own renderer) on a sketch of a toolbar, at the chosen size and
/// with labels built from the chosen characters. The second badge shows a typed prefix.
struct HintBadgePreview: View {
    // MARK: - Internal

    let characters: String
    let scale: Double

    var body: some View {
        let labels = Self.labels(from: characters, count: 3)
        HStack(spacing: 18) {
            ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.background)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.separator))
                        .frame(width: 84, height: 30)
                        .overlay {
                            Capsule().fill(.quaternary).frame(width: 44, height: 6)
                        }
                    Image(nsImage: Self.badgeImage(HintBadgeKey(
                        hint: label,
                        typed: index == 1 ? String(label.prefix(1)) : "",
                        style: .standard,
                        scale: CGFloat(scale)
                    )))
                    .offset(x: -8, y: -10)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Preview: hint labels \(labels.joined(separator: ", "))"))
    }

    /// Two-letter labels in the order the scanner hands them out (`generateHints`): first key, then each next key.
    static func labels(from characters: String, count: Int) -> [String] {
        let unique = characters.reduce(into: [Character]()) { result, character in
            if !result.contains(character) {
                result.append(character)
            }
        }
        guard let first = unique.first else {
            return []
        }
        return unique.prefix(count).map { String([first, $0]) }
    }

    // MARK: - Private

    private static func badgeImage(_ key: HintBadgeKey) -> NSImage {
        let drawing = HintBadgeDrawing(key: key)
        let bounds = drawing.damageBounds(center: .zero)
        let image = NSImage(size: bounds.size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }
            drawing.draw(center: CGPoint(x: -bounds.minX, y: -bounds.minY), in: context)
            return true
        }
        image.accessibilityDescription = nil
        return image
    }
}
