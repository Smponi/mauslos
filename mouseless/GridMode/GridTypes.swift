//
//  GridTypes.swift
//  mouseless
//
//  Grid-Mode data structures - Two-key selection system
//

import Foundation
import CoreGraphics
import SwiftUI

// MARK: - Grid State

/// Current state of grid mode
enum GridModeState: Equatable {
    case selectingColumn          // Waiting for first key (column)
    case selectingCell(column: Int)  // Column selected, waiting for cell key
    case cellSelected(column: Int, row: Int)  // Cell selected, can fine-tune or click
}

// MARK: - Grid Configuration

/// Grid layout: 10 columns × 30 rows
struct GridConfiguration {
    let columns: Int = 10      // Home row keys: A S D F G H J K L ;
    let rows: Int = 30         // 3 keyboard rows × 10 keys each
    let screenFrame: CGRect

    var cellWidth: CGFloat { screenFrame.width / CGFloat(columns) }
    var cellHeight: CGFloat { screenFrame.height / CGFloat(rows) }

    func cellFrame(column: Int, row: Int) -> CGRect? {
        guard column >= 0, column < columns, row >= 0, row < rows else { return nil }

        return CGRect(
            x: screenFrame.minX + CGFloat(column) * cellWidth,
            y: screenFrame.minY + CGFloat(row) * cellHeight,
            width: cellWidth,
            height: cellHeight
        )
    }

    func cellCenter(column: Int, row: Int) -> CGPoint? {
        guard let frame = cellFrame(column: column, row: row) else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Get position within a cell based on key index (0-29)
    /// Divides cell into 3×10 sub-grid matching keyboard layout
    func positionInCell(column: Int, row: Int, subIndex: Int) -> CGPoint? {
        guard let frame = cellFrame(column: column, row: row) else { return nil }

        let subRow = subIndex / 10    // 0, 1, or 2
        let subCol = subIndex % 10    // 0-9

        let subWidth = frame.width / 10
        let subHeight = frame.height / 3

        return CGPoint(
            x: frame.minX + CGFloat(subCol) * subWidth + subWidth / 2,
            y: frame.minY + CGFloat(subRow) * subHeight + subHeight / 2
        )
    }
}

// MARK: - Key Mapping

/// Maps home row keys to column indices
struct GridKeyMapping {
    /// Home row keycodes for column selection (A S D F G H J K L ;)
    static let columnKeyCodes: [UInt16] = [
        0x00, // A
        0x01, // S
        0x02, // D
        0x03, // F
        0x05, // G
        0x04, // H
        0x26, // J
        0x28, // K
        0x25, // L
        0x29  // ;
    ]

    /// All keyboard keycodes for cell selection (3 rows × 10 keys = 30)
    static let cellKeyCodes: [UInt16] = [
        // Top row: Q W E R T Y U I O P
        0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x10, 0x20, 0x22, 0x1F, 0x23,
        // Home row: A S D F G H J K L ;
        0x00, 0x01, 0x02, 0x03, 0x05, 0x04, 0x26, 0x28, 0x25, 0x29,
        // Bottom row: Z X C V B N M , . /
        0x06, 0x07, 0x08, 0x09, 0x0B, 0x2D, 0x2E, 0x2B, 0x2F, 0x2C
    ]

    /// Get column index for keycode (0-9), nil if not a column key
    static func columnIndex(for keyCode: UInt16) -> Int? {
        columnKeyCodes.firstIndex(of: keyCode)
    }

    /// Get cell/row index for keycode (0-29), nil if not a cell key
    static func cellIndex(for keyCode: UInt16) -> Int? {
        cellKeyCodes.firstIndex(of: keyCode)
    }

    /// Get display character for column index
    static func columnCharacter(_ index: Int) -> String {
        guard index >= 0, index < columnKeyCodes.count else { return "" }
        return SystemKeyboardLayout.character(for: columnKeyCodes[index])
            .map { String($0).uppercased() } ?? ""
    }

    /// Get display character for cell index
    static func cellCharacter(_ index: Int) -> String {
        guard index >= 0, index < cellKeyCodes.count else { return "" }
        return SystemKeyboardLayout.character(for: cellKeyCodes[index])
            .map { String($0).uppercased() } ?? ""
    }
}

// MARK: - Column Colors

/// Color scheme for columns
struct GridColors {
    /// Base colors for each column (rainbow-ish)
    static let columnBaseColors: [Color] = [
        Color(hue: 0.0, saturation: 0.4, brightness: 0.8),   // Red
        Color(hue: 0.08, saturation: 0.4, brightness: 0.8),  // Orange
        Color(hue: 0.15, saturation: 0.4, brightness: 0.8),  // Yellow-Orange
        Color(hue: 0.22, saturation: 0.4, brightness: 0.8),  // Yellow
        Color(hue: 0.35, saturation: 0.4, brightness: 0.8),  // Green
        Color(hue: 0.50, saturation: 0.4, brightness: 0.8),  // Cyan
        Color(hue: 0.58, saturation: 0.4, brightness: 0.8),  // Blue
        Color(hue: 0.70, saturation: 0.4, brightness: 0.8),  // Purple
        Color(hue: 0.80, saturation: 0.4, brightness: 0.8),  // Magenta
        Color(hue: 0.90, saturation: 0.4, brightness: 0.8),  // Pink
    ]

    /// Get color for a specific cell
    static func cellColor(column: Int, row: Int) -> Color {
        guard column >= 0, column < columnBaseColors.count else {
            return .gray
        }

        let baseColor = columnBaseColors[column]
        // Slightly vary brightness based on row
        let rowVariation = Double(row % 6) * 0.02 - 0.05
        return baseColor.opacity(0.4 + rowVariation)
    }

    /// Apple system blue for selected cell
    static let selectedColor = Color.blue

    /// Faded color for non-selected columns
    static let fadedColor = Color.gray.opacity(0.2)
}

// MARK: - Grid Action

/// Action to perform on click
enum GridClickAction: Int, CaseIterable, Codable {
    case leftClick = 0
    case rightClick = 1

    var label: String {
        switch self {
        case .leftClick: return "Left Click"
        case .rightClick: return "Right Click"
        }
    }
}
