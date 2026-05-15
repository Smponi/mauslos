import Carbon
import SwiftUI

// MARK: - HintKeyboardPickerView

struct HintKeyboardPickerView: View {
    // MARK: - Internal

    @Binding var characters: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(layoutRows.enumerated()), id: \.offset) { idx, row in
                HStack(spacing: 4) {
                    // Physical stagger: each row shifts right by ~half a key unit
                    Spacer().frame(width: CGFloat(idx) * 15)
                    ForEach(row) { key in
                        let active = characters.contains(key.value)
                        Button { toggle(key.value) } label: {
                            Text(key.display)
                                .font(.system(size: 12, weight: active ? .semibold : .regular, design: .monospaced))
                                .frame(width: 26, height: 24)
                                .foregroundColor(active ? .white : .secondary)
                                .background(
                                    active
                                        ? Color.accentColor.opacity(0.85)
                                        : Color.secondary.opacity(0.12)
                                )
                                .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                        .help(active ? "Remove \(key.display)" : "Add \(key.display)")
                    }
                    Spacer()
                }
            }
            Text(characters.isEmpty ? "No characters selected" : characters)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
                .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Private

    private struct KeyInfo: Identifiable {
        let id: UInt16 // virtual key code
        let display: String // shown on key (uppercased)
        let value: String // stored in hintCharacters (lowercased)
    }

    /// Hardware key-code rows — physical position, layout-independent
    private let rowKeyCodes: [[UInt16]] = [
        [12, 13, 14, 15, 17, 16, 32, 34, 31, 35], // top letter row
        [0, 1, 2, 3, 5, 4, 38, 40, 37], // home row
        [6, 7, 8, 9, 11, 45, 46], // bottom letter row
    ]

    private var layoutRows: [[KeyInfo]] {
        rowKeyCodes.map { codes in
            codes.compactMap { code in
                let char = unicodeChar(for: code)
                guard !char.isEmpty, !char.unicodeScalars.contains(where: \.properties.isWhitespace) else {
                    return nil
                }
                return KeyInfo(id: code, display: char.uppercased(), value: char.lowercased())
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

    /// Translates a virtual key code to the character it produces in the current keyboard layout.
    private func unicodeChar(for keyCode: UInt16) -> String {
        let source =
            TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
                ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        guard let dataRef = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else {
            return ""
        }

        let layoutData = Unmanaged<CFData>.fromOpaque(dataRef).takeUnretainedValue() as Data
        return layoutData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) -> String in
            guard let base = ptr.baseAddress else {
                return ""
            }
            let layout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            var deadKeyState: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown),
                0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState, 4, &length, &chars
            )
            guard status == noErr, length > 0 else {
                return ""
            }
            return String(chars[..<length].compactMap { Unicode.Scalar($0).map(Character.init) })
        }
    }
}
