//
//  SystemKeyboardLayout.swift
//  mouseless
//
//  Provides keyboard layout detection and key-to-grid mapping
//

import Carbon
import Cocoa

/// Detects the current system keyboard layout and provides key-to-grid mapping
/// Uses physical keycodes for layout-independent positioning
class SystemKeyboardLayout {
    /// Physical keycodes by row (same physical positions regardless of layout)
    /// Row 0: Q W E R T Y U I O P (top row)
    /// Row 1: A S D F G H J K L ; (home row)
    /// Row 2: Z X C V B N M , . / (bottom row)
    static let physicalRows: [[UInt16]] = [
        // Top row (Q W E R T Y U I O P)
        [0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x10, 0x20, 0x22, 0x1F, 0x23],
        // Home row (A S D F G H J K L ;)
        [0x00, 0x01, 0x02, 0x03, 0x05, 0x04, 0x26, 0x28, 0x25, 0x29],
        // Bottom row (Z X C V B N M , . /)
        [0x06, 0x07, 0x08, 0x09, 0x0B, 0x2D, 0x2E, 0x2B, 0x2F, 0x2C],
    ]

    /// Number of rows in the keyboard grid
    static var rowCount: Int {
        physicalRows.count
    }

    /// Number of columns (keys per row)
    static var columnCount: Int {
        physicalRows.first?.count ?? 10
    }

    /// Maps a keycode to (row, column) grid position
    /// Returns nil if keycode is not part of the grid
    static func gridPosition(for keyCode: UInt16) -> (row: Int, column: Int)? {
        for (rowIndex, row) in physicalRows.enumerated() {
            if let colIndex = row.firstIndex(of: keyCode) {
                return (row: rowIndex, column: colIndex)
            }
        }
        return nil
    }

    /// Gets the keycode at a specific grid position
    static func keyCode(at row: Int, column: Int) -> UInt16? {
        guard row >= 0, row < physicalRows.count,
              column >= 0, column < physicalRows[row].count
        else {
            return nil
        }
        return physicalRows[row][column]
    }

    /// Returns the display character for a keycode based on current input source
    /// Uses CGEvent/NSEvent to get the actual character for the current keyboard layout
    static func character(for keyCode: UInt16) -> Character? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else {
            return nil
        }

        guard let nsEvent = NSEvent(cgEvent: event),
              let chars = nsEvent.charactersIgnoringModifiers?.lowercased(),
              let char = chars.first
        else {
            return nil
        }

        return char
    }

    /// Gets the display character for a grid position
    static func displayCharacter(row: Int, column: Int) -> String {
        guard let keyCode = keyCode(at: row, column: column) else {
            return ""
        }
        return character(for: keyCode).map { String($0).uppercased() } ?? ""
    }

    /// Returns all grid keys with their resolved characters for the current layout
    static func getAllGridKeys() -> [[String]] {
        physicalRows.map { row in
            row.map { keyCode in
                character(for: keyCode).map { String($0).uppercased() } ?? "?"
            }
        }
    }

    /// Checks if a keycode is part of the grid
    static func isGridKey(_ keyCode: UInt16) -> Bool {
        gridPosition(for: keyCode) != nil
    }
}
