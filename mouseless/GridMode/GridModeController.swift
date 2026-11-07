//
//  GridModeController.swift
//  mouseless
//
//  Main controller for Grid Mode - Two-key selection system
//

import Cocoa

class GridModeController: GridModeControlling {
    // MARK: - Lifecycle

    /// `displayUnderCursor` picks the target display at activation (injected for multi-display fixtures).
    init(
        settings: SettingsProviding = UserSettings.shared,
        displayUnderCursor: @escaping () -> DisplayGeometry.Display? = { ScreenGeometry.displayUnderCursor() }
    ) {
        self.settings = settings
        self.displayUnderCursor = displayUnderCursor
    }

    // MARK: - Internal

    weak var delegate: GridModeDelegate?

    private(set) var state: GridModeState = .selectingColumn
    private(set) var isActive = false

    /// Check if movement should be allowed (cell is selected)
    var allowsMovement: Bool {
        guard isActive else {
            return false
        }
        if case .cellSelected = state {
            return true
        }
        return false
    }

    // MARK: - Public Interface

    func activate() {
        guard !isActive else {
            return
        }
        isActive = true

        // The display under the cursor, not `NSScreen.main` (the one with the key window).
        guard let display = displayUnderCursor() else {
            deactivate()
            delegate?.gridModeDidCancel()
            return
        }

        config = GridConfiguration(display: display)
        state = .selectingColumn
        selectedColumn = nil
        selectedRow = nil

        // Reuse existing window - just update and show
        updateOverlay()

        logInfo(.gridMode, "Activated - waiting for column")
    }

    func deactivate() {
        overlayWindow?.dismiss()
        config = nil
        state = .selectingColumn
        selectedColumn = nil
        selectedRow = nil
        isActive = false
        logInfo(.gridMode, "Deactivated")
    }

    /// Handle a key press. Returns true if the key was consumed.
    func handleKeyCode(_ keyCode: UInt16, modifiers: CGEventFlags) -> Bool {
        guard isActive else {
            return false
        }

        switch state {
        case .selectingColumn:
            return handleColumnSelection(keyCode: keyCode)

        case .selectingCell:
            return handleCellSelection(keyCode: keyCode, modifiers: modifiers)

        case let .cellSelected(column, row):
            return handleCellAction(keyCode: keyCode, modifiers: modifiers, column: column, row: row)
        }
    }

    /// Handle backspace - go back one step
    func handleBackspace() -> Bool {
        guard isActive else {
            return false
        }

        switch state {
        case .selectingColumn:
            // Already at start, can't go back
            return false

        case .selectingCell:
            // Go back to column selection
            state = .selectingColumn
            selectedColumn = nil
            updateOverlay()
            logDebug(.gridMode, "Back to column selection")
            return true

        case .cellSelected:
            // Go back to cell selection within same column
            if let col = selectedColumn {
                state = .selectingCell(column: col)
                selectedRow = nil
                updateOverlay()
                logDebug(.gridMode, "Back to cell selection in column \(col)")
                return true
            }
            return false
        }
    }

    /// Handle movement keys when cell is selected
    func handleMovement(dx _: CGFloat, dy _: CGFloat) {
        guard isActive, case .cellSelected = state else {
            return
        }
        // Movement is handled by EventTapManager, we just need to be in the right state
    }

    // MARK: - Private

    private let settings: SettingsProviding
    private let displayUnderCursor: () -> DisplayGeometry.Display?

    /// Reusable overlay window, created only after Grid mode activates.
    private var overlayWindow: GridOverlayWindow?

    private var config: GridConfiguration?

    // Currently selected column and row
    private var selectedColumn: Int?
    private var selectedRow: Int?

    // MARK: - Private Handlers

    private func handleColumnSelection(keyCode: UInt16) -> Bool {
        guard let colIndex = GridKeyMapping.columnIndex(for: keyCode) else {
            return false
        }

        selectedColumn = colIndex
        state = .selectingCell(column: colIndex)
        updateOverlay()
        logDebug(.gridMode, "Column \(colIndex) selected")
        return true
    }

    private func handleCellSelection(keyCode: UInt16, modifiers _: CGEventFlags) -> Bool {
        guard let column = selectedColumn,
              let rowIndex = GridKeyMapping.cellIndex(for: keyCode),
              let cfg = config
        else {
            return false
        }

        selectedRow = rowIndex
        state = .cellSelected(column: column, row: rowIndex)

        // Move cursor to cell center
        if let center = cfg.cellCenter(column: column, row: rowIndex) {
            delegate?.gridModeDidMoveCursor(to: center)
        }

        updateOverlay()
        logDebug(.gridMode, "Cell (\(column), \(rowIndex)) selected")
        return true
    }

    private func handleCellAction(keyCode: UInt16, modifiers: CGEventFlags, column: Int, row: Int) -> Bool {
        guard let cfg = config else {
            return false
        }

        // Space (0x31) or Enter (0x24) = action at current cursor position
        if keyCode == 0x31 || keyCode == 0x24 {
            guard let center = cfg.cellCenter(column: column, row: row) else {
                logWarn(.gridMode, "Selected grid cell has no center; cancelling selection")
                deactivate()
                delegate?.gridModeDidCancel()
                return true
            }
            let action = determineClickAction(modifiers: modifiers)
            deactivate()
            delegate?.gridModeDidSelectPosition(center, action: action)
            return true
        }

        // Any cell key = action at sub-position within cell
        if let subIndex = GridKeyMapping.cellIndex(for: keyCode) {
            if let position = cfg.positionInCell(column: column, row: row, subIndex: subIndex) {
                let action = determineClickAction(modifiers: modifiers)
                deactivate()
                delegate?.gridModeDidSelectPosition(position, action: action)
                return true
            }
        }

        return false
    }

    private func determineClickAction(modifiers: CGEventFlags) -> GridClickAction {
        if modifiers.contains(settings.gridRightClickModifier.flag) {
            logDebug(.gridMode, "Action: rightClick")
            return .rightClick
        }
        logDebug(.gridMode, "Action: leftClick")
        return .leftClick
    }

    // MARK: - Overlay Update

    private func updateOverlay() {
        if overlayWindow == nil {
            overlayWindow = GridOverlayWindow()
        }
        guard let cfg = config else {
            return
        }
        overlayWindow?.showGrid(
            config: cfg,
            state: state,
            selectedColumn: selectedColumn,
            selectedRow: selectedRow
        )
    }
}
