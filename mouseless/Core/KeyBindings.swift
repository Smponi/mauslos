import Carbon

enum KeyBindings {
    // MARK: - Internal

    nonisolated enum Action {
        case moveUp
        case moveDown
        case moveLeft
        case moveRight
        case moveUpFast
        case moveDownFast
        case moveLeftFast
        case moveRightFast
        case click
        case rightClick
        case doubleClick
        case scrollUp
        case scrollDown
        case scrollLeft
        case scrollRight
        case dragToggle
        case hintMode
        case escape
        case none
    }

    static func action(for keyCode: UInt16, withShift: Bool) -> Action {
        guard let base = bindings[keyCode] else {
            return .none
        }

        if withShift {
            switch base {
            case .moveUp: return .moveUpFast
            case .moveDown: return .moveDownFast
            case .moveLeft: return .moveLeftFast
            case .moveRight: return .moveRightFast
            default: return base
            }
        }

        return base
    }

    /// Für Hint Mode: Buchstabe aus KeyCode
    static func character(for keyCode: UInt16) -> Character? {
        let mapping: [UInt16: Character] = [
            0x00: "a", 0x01: "s", 0x02: "d", 0x03: "f",
            0x04: "h", 0x05: "g", 0x06: "z", 0x07: "x",
            0x08: "c", 0x09: "v", 0x0B: "b", 0x0C: "q",
            0x0D: "w", 0x0E: "e", 0x0F: "r", 0x10: "y",
            0x11: "t", 0x20: "u", 0x22: "i", 0x1F: "o",
            0x23: "p", 0x25: "l", 0x26: "j", 0x28: "k",
            0x2D: "n", 0x2E: "m",
        ]
        return mapping[keyCode]
    }

    // MARK: - Private

    private static let bindings: [UInt16: Action] = [
        0x10: .moveLeft, // Y
        0x20: .moveDown, // U
        0x22: .moveUp, // I
        0x1F: .moveRight, // O

        0x31: .click, // Space
        0x0C: .click, // Q
        0x0E: .rightClick, // E
        0x21: .doubleClick, // [

        0x0B: .scrollUp, // B
        0x09: .scrollDown, // V
        0x06: .scrollLeft, // Z
        0x07: .scrollRight, // X

        0x02: .dragToggle, // D
        0x03: .hintMode, // F
        0x35: .escape, // Escape
    ]
}
