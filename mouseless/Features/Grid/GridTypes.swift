//
//  GridTypes.swift
//  mouseless
//
//  Grid-Mode data structures - Two-key selection system
//

import CoreGraphics
import Foundation

// MARK: - GridModeState

/// Current state of grid mode
nonisolated enum GridModeState: Equatable {
    case selectingColumn // Waiting for first key (column)
    case selectingCell(column: Int) // Column selected, waiting for cell key
    case cellSelected(column: Int, row: Int) // Cell selected, can fine-tune or click
}

// MARK: - GridConfiguration

/// Grid layout on one display: 10 columns × 30 rows. Cells are computed in the display's local, top-left space —
/// the same space `GridOverlayView` draws in — and become global points exactly once, at the public accessors.
struct GridConfiguration {
    // MARK: - Lifecycle

    init(display: DisplayGeometry.Display) {
        displayFrame = display.frame
        windowFrame = display.appKitFrame
    }

    // MARK: - Internal

    let columns = 10 // Home row keys: A S D F G H J K L ;
    let rows = 30 // 3 keyboard rows × 10 keys each
    /// Target display in global coordinates; cell positions are relative to its top-left corner.
    let displayFrame: GlobalRect
    /// The same display in AppKit coordinates, for the overlay window.
    let windowFrame: AppKitRect

    var size: CGSize {
        displayFrame.cgRect.size
    }

    var cellWidth: CGFloat {
        size.width / CGFloat(columns)
    }

    var cellHeight: CGFloat {
        size.height / CGFloat(rows)
    }

    /// Cell rect in the display's local top-left space (row 0 at the top).
    func localCellFrame(column: Int, row: Int) -> CGRect? {
        guard column >= 0, column < columns, row >= 0, row < rows else {
            return nil
        }

        return CGRect(
            x: CGFloat(column) * cellWidth,
            y: CGFloat(row) * cellHeight,
            width: cellWidth,
            height: cellHeight
        )
    }

    func globalCellFrame(column: Int, row: Int) -> GlobalRect? {
        guard let frame = localCellFrame(column: column, row: row) else {
            return nil
        }
        let origin = displayFrame.globalPoint(atLocal: frame.origin)
        return GlobalRect(x: origin.x, y: origin.y, width: frame.width, height: frame.height)
    }

    func cellCenter(column: Int, row: Int) -> GlobalPoint? {
        guard let frame = localCellFrame(column: column, row: row) else {
            return nil
        }
        return displayFrame.globalPoint(atLocal: CGPoint(x: frame.midX, y: frame.midY))
    }

    /// Get position within a cell based on key index (0-29)
    /// Divides cell into 3×10 sub-grid matching keyboard layout
    func positionInCell(column: Int, row: Int, subIndex: Int) -> GlobalPoint? {
        guard let frame = localCellFrame(column: column, row: row) else {
            return nil
        }

        let subRow = subIndex / 10 // 0, 1, or 2
        let subCol = subIndex % 10 // 0-9

        let subWidth = frame.width / 10
        let subHeight = frame.height / 3

        return displayFrame.globalPoint(atLocal: CGPoint(
            x: frame.minX + CGFloat(subCol) * subWidth + subWidth / 2,
            y: frame.minY + CGFloat(subRow) * subHeight + subHeight / 2
        ))
    }
}

// MARK: - GridKeyMapping

/// Maps home row keys to column indices
enum GridKeyMapping {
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
        0x29, // ;
    ]

    /// All keyboard keycodes for cell selection (3 rows × 10 keys = 30)
    static let cellKeyCodes: [UInt16] = [
        // Top row: Q W E R T Y U I O P
        0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x10, 0x20, 0x22, 0x1F, 0x23,
        // Home row: A S D F G H J K L ;
        0x00, 0x01, 0x02, 0x03, 0x05, 0x04, 0x26, 0x28, 0x25, 0x29,
        // Bottom row: Z X C V B N M , . /
        0x06, 0x07, 0x08, 0x09, 0x0B, 0x2D, 0x2E, 0x2B, 0x2F, 0x2C,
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
        guard index >= 0, index < columnKeyCodes.count else {
            return ""
        }
        return SystemKeyboardLayout.character(for: columnKeyCodes[index])
            .map { String($0).uppercased() } ?? ""
    }

    /// Get display character for cell index
    static func cellCharacter(_ index: Int) -> String {
        guard index >= 0, index < cellKeyCodes.count else {
            return ""
        }
        return SystemKeyboardLayout.character(for: cellKeyCodes[index])
            .map { String($0).uppercased() } ?? ""
    }
}

// MARK: - GridClickIntent

/// What a Grid commit does, from the modifiers held at that moment. One pure function feeds both the intent strip
/// and the posted click, so what the strip shows is what Grid does.
nonisolated struct GridClickIntent: Equatable, Sendable {
    // MARK: - Lifecycle

    init(isRightClick: Bool = false, passedModifiers: CGEventFlags = []) {
        self.isRightClick = isRightClick
        self.passedModifiers = passedModifiers
    }

    init(flags: CGEventFlags, rules: GridModifierRules) {
        self.init(
            isRightClick: rules.rightClick.map { flags.contains($0.flag) } ?? false,
            passedModifiers: rules.passed.reduce(into: CGEventFlags()) { result, key in
                if flags.contains(key.flag) {
                    result.insert(key.flag)
                }
            }
        )
    }

    // MARK: - Internal

    static let plain = GridClickIntent()

    /// The right-click modifier (default ⌃, as ⌃-click on the Mac) was held.
    var isRightClick: Bool
    /// Modifiers handed to the click as real flags (⌘-click: new tab, add to selection).
    var passedModifiers: CGEventFlags

    /// `base` is the Space click config (default left single). Right-click replaces its button and count.
    @MainActor
    func click(base: MouseClick) -> MouseClick {
        MouseClick(
            button: isRightClick ? .right : base.button,
            count: isRightClick ? 1 : base.count,
            modifiers: base.modifiers.union(passedModifiers)
        )
    }
}

// MARK: - GridModifierRules

/// Which held modifiers mean something at a Grid commit. Activation modifiers never do: the layer may still be held
/// from the entry. ⇧ is never passed: in Grid it is the precision modifier for nudging and often still held.
nonisolated struct GridModifierRules: Equatable, Sendable {
    // MARK: - Lifecycle

    init(rightClick: ModifierKey, activation: ActivationModifierSet) {
        let reserved = Set(activation.keys)
        self.rightClick = reserved.contains(rightClick) ? nil : rightClick
        passed = Self.passable.filter { $0 != rightClick && !reserved.contains($0) }
    }

    // MARK: - Internal

    static let passable: [ModifierKey] = [.command]

    /// Nil when the configured key is an activation modifier (it would right-click every commit).
    let rightClick: ModifierKey?
    let passed: [ModifierKey]

    /// Bits that change the intent; flagsChanged outside them never redraws.
    var relevantFlags: CGEventFlags {
        (passed + [rightClick].compactMap(\.self)).reduce(into: CGEventFlags()) { $0.insert($1.flag) }
    }
}

// MARK: - GridCommit

/// The user finished a Grid pick. Values only; the delegate decides drag pick vs click.
nonisolated struct GridCommit: Equatable, Sendable {
    enum Target: Equatable, Sendable {
        /// Space/Return: where the pointer is (the cell center, or wherever nudging moved it).
        case pointer
        /// A position key: that sub-position of the cell.
        case position(GlobalPoint)
    }

    let target: Target
    let cellCenter: GlobalPoint
    let cell: GlobalRect
    let intent: GridClickIntent
}
