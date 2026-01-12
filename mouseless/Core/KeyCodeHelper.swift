import Carbon.HIToolbox
import Foundation

/// Helper for converting keycodes to displayable characters using the current keyboard layout
enum KeyCodeHelper {
    // MARK: - Internal

    /// Returns the character for a keycode using the current keyboard layout
    static func character(for keyCode: UInt16) -> String {
        // Special keys that need symbols (before keyboard layout check)
        if let specialSymbol = specialKeySymbol(for: keyCode) {
            return specialSymbol
        }

        // Try to get character from current keyboard layout
        if let char = characterFromKeyboardLayout(keyCode: keyCode) {
            // Don't return invisible characters
            let trimmed = char.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return char.uppercased()
            }
        }

        // Fallback to static mapping for special keys
        return fallbackName(for: keyCode)
    }

    /// Display string for a sequence of keycodes
    static func display(for keyCodes: [UInt16]) -> String {
        keyCodes.map { character(for: $0) }.joined(separator: " ")
    }

    // MARK: - Private

    /// Returns symbol for special keys that need visible representation
    private static func specialKeySymbol(for keyCode: UInt16) -> String? {
        switch keyCode {
        case 0x31: "␣" // Space - use visible symbol
        case 0x30: "⇥" // Tab
        case 0x24: "↩" // Return/Enter
        case 0x33: "⌫" // Delete/Backspace
        case 0x35: "⎋" // Escape
        default: nil
        }
    }

    /// Get character from current keyboard layout using Carbon APIs
    private static func characterFromKeyboardLayout(keyCode: UInt16) -> String? {
        guard let keyboard = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let layoutData = TISGetInputSourceProperty(keyboard, kTISPropertyUnicodeKeyLayoutData)
        else {
            return nil
        }

        let keyboardLayout = unsafeBitCast(layoutData, to: CFData.self)
        let keyboardLayoutPtr = CFDataGetBytePtr(keyboardLayout)
        let layoutPtr = unsafeBitCast(keyboardLayoutPtr, to: UnsafePointer<UCKeyboardLayout>.self)

        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var actualLength = 0

        let status = UCKeyTranslate(
            layoutPtr,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            0, // No modifiers
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &actualLength,
            &chars
        )

        guard status == noErr, actualLength > 0 else {
            return nil
        }

        let character = String(utf16CodeUnits: chars, count: actualLength)

        // Filter out control characters
        if character.unicodeScalars.first?.isASCII == true,
           let scalar = character.unicodeScalars.first,
           scalar.value < 32 {
            return nil
        }

        return character.isEmpty ? nil : character
    }

    /// Fallback names for special keys
    private static func fallbackName(for keyCode: UInt16) -> String {
        switch keyCode {
        // Special keys
        case 0x31: "Space"
        case 0x24: "Return"
        case 0x33: "Delete"
        case 0x30: "Tab"
        case 0x35: "Esc"
        case 0x7E: "Up"
        case 0x7D: "Down"
        case 0x7B: "Left"
        case 0x7C: "Right"
        // Function keys
        case 0x7A: "F1"
        case 0x78: "F2"
        case 0x63: "F3"
        case 0x76: "F4"
        case 0x60: "F5"
        case 0x61: "F6"
        case 0x62: "F7"
        case 0x64: "F8"
        case 0x65: "F9"
        case 0x6D: "F10"
        case 0x67: "F11"
        case 0x6F: "F12"
        // Keypad
        case 0x52: "KP0"
        case 0x53: "KP1"
        case 0x54: "KP2"
        case 0x55: "KP3"
        case 0x56: "KP4"
        case 0x57: "KP5"
        case 0x58: "KP6"
        case 0x59: "KP7"
        case 0x5B: "KP8"
        case 0x5C: "KP9"
        default:
            String(format: "0x%02X", keyCode)
        }
    }
}
