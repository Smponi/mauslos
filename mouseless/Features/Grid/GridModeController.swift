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
    /// `intentDelay`: how long a chosen cell waits before it explains itself (the intent strip).
    init(
        settings: SettingsProviding = UserSettings.shared,
        intentDelay: Duration = .milliseconds(450),
        displayUnderCursor: @escaping () -> DisplayGeometry.Display? = { ScreenGeometry.displayUnderCursor() }
    ) {
        self.settings = settings
        self.intentDelay = intentDelay
        self.displayUnderCursor = displayUnderCursor
    }

    // MARK: - Internal

    weak var delegate: GridModeDelegate?

    /// False while Grid picks a drag source or target: a commit picks, it does not click, so no intent strip.
    var offersClickIntent = true

    private(set) var state: GridModeState = .selectingColumn
    private(set) var isActive = false
    /// What a commit would do right now; drives the intent strip.
    private(set) var intent = GridClickIntent.plain
    /// True once the chosen cell has shown its intent strip (hesitation or a modifier).
    private(set) var isIntentVisible = false

    /// The pending hesitation reveal (tests await it instead of sleeping).
    var pendingIntentReveal: Task<Void, Never>? {
        hesitation
    }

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
        rules = GridModifierRules(rightClick: settings.gridRightClickModifier, activation: settings.activationModifiers)
        state = .selectingColumn
        intent = .plain
        aim = nil
        hideIntent()

        // Reuse existing window - just update and show
        updateOverlay()

        logInfo(.gridMode, "Activated - waiting for column")
    }

    func deactivate() {
        hideIntent()
        overlayWindow?.dismiss()
        config = nil
        state = .selectingColumn
        aim = nil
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
            return handleCellSelection(keyCode: keyCode)

        case let .cellSelected(column, row):
            return handleCellAction(keyCode: keyCode, modifiers: modifiers, column: column, row: row)
        }
    }

    /// Modifiers changed while Grid is open. Only bits that change the intent redraw; a meaningful modifier shows
    /// the strip at once (the user is asking what it does).
    func handleFlagsChanged(_ flags: CGEventFlags) {
        guard isActive else {
            return
        }
        let next = GridClickIntent(flags: flags, rules: rules)
        let changed = next != intent
        intent = next
        guard case .cellSelected = state, offersClickIntent else {
            return
        }
        if !flags.isDisjoint(with: rules.relevantFlags) {
            revealIntent()
        } else if changed {
            updateOverlay()
        }
    }

    /// The pointer moved while a cell is chosen (nudging): the aim mark follows, Space clicks there.
    func pointerDidMove(to point: GlobalPoint) {
        guard isActive, case .cellSelected = state, offersClickIntent, let config else {
            return
        }
        let local = config.displayFrame.localRect(of: GlobalRect(x: point.x, y: point.y, width: 0, height: 0)).origin
        aim = local
        overlayWindow?.moveAim(to: local)
    }

    /// Handle backspace - go back one step
    func handleBackspace() -> Bool {
        guard isActive else {
            return false
        }

        switch state {
        case .selectingColumn:
            return false

        case .selectingCell:
            state = .selectingColumn
            updateOverlay()
            logDebug(.gridMode, "Back to column selection")
            return true

        case let .cellSelected(column, _):
            state = .selectingCell(column: column)
            aim = nil
            hideIntent()
            updateOverlay()
            logDebug(.gridMode, "Back to cell selection in column \(column)")
            return true
        }
    }

    // MARK: - Private

    private static let space: UInt16 = 0x31
    private static let returnKey: UInt16 = 0x24

    private let settings: SettingsProviding
    private let intentDelay: Duration
    private let displayUnderCursor: () -> DisplayGeometry.Display?

    /// Reusable overlay window, created only after Grid mode activates.
    private var overlayWindow: GridOverlayWindow?

    private var config: GridConfiguration?
    private var rules = GridModifierRules(rightClick: .control, activation: .default)
    /// Where Space clicks, in the display's local space; nil = no cell chosen.
    private var aim: CGPoint?
    private var hesitation: Task<Void, Never>?

    // MARK: - Private Handlers

    private func handleColumnSelection(keyCode: UInt16) -> Bool {
        guard let colIndex = GridKeyMapping.columnIndex(for: keyCode) else {
            return false
        }

        state = .selectingCell(column: colIndex)
        updateOverlay()
        logDebug(.gridMode, "Column \(colIndex) selected")
        return true
    }

    private func handleCellSelection(keyCode: UInt16) -> Bool {
        guard case let .selectingCell(column) = state,
              let rowIndex = GridKeyMapping.cellIndex(for: keyCode),
              let cfg = config
        else {
            return false
        }

        state = .cellSelected(column: column, row: rowIndex)

        // Move cursor to cell center
        if let center = cfg.cellCenter(column: column, row: rowIndex) {
            delegate?.gridModeDidMoveCursor(to: center)
        }
        aim = cfg.localCellFrame(column: column, row: rowIndex).map { CGPoint(x: $0.midX, y: $0.midY) }
        restartHesitation()
        updateOverlay()
        logDebug(.gridMode, "Cell (\(column), \(rowIndex)) selected")
        return true
    }

    private func handleCellAction(keyCode: UInt16, modifiers: CGEventFlags, column: Int, row: Int) -> Bool {
        guard let cfg = config,
              let center = cfg.cellCenter(column: column, row: row),
              let cell = cfg.globalCellFrame(column: column, row: row)
        else {
            return false
        }

        let target: GridCommit.Target
        if keyCode == Self.space || keyCode == Self.returnKey {
            target = .pointer
        } else if let subIndex = GridKeyMapping.cellIndex(for: keyCode),
                  let position = cfg.positionInCell(column: column, row: row, subIndex: subIndex) {
            target = .position(position)
        } else {
            restartHesitation()
            return false
        }

        // The key-down's own flags are the truth; a flagsChanged may still be queued behind it.
        let commit = GridCommit(
            target: target,
            cellCenter: center,
            cell: cell,
            intent: GridClickIntent(flags: modifiers, rules: rules)
        )
        deactivate()
        delegate?.gridModeDidCommit(commit)
        return true
    }

    // MARK: - Intent strip

    /// Every key in a chosen cell restarts the wait: fluent typing never sees the strip, hesitation does.
    private func restartHesitation() {
        hesitation?.cancel()
        guard offersClickIntent, !isIntentVisible else {
            return
        }
        let delay = intentDelay
        hesitation = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else {
                return
            }
            self?.revealIntent()
        }
    }

    private func revealIntent() {
        hesitation?.cancel()
        hesitation = nil
        guard isActive, case .cellSelected = state, offersClickIntent else {
            return
        }
        isIntentVisible = true
        updateOverlay()
    }

    private func hideIntent() {
        hesitation?.cancel()
        hesitation = nil
        isIntentVisible = false
    }

    private func intentStrip() -> GridIntentStrip? {
        guard isIntentVisible, offersClickIntent else {
            return nil
        }
        return GridIntentStrip(rules: rules, intent: intent)
    }

    // MARK: - Overlay Update

    private func updateOverlay() {
        if overlayWindow == nil {
            overlayWindow = GridOverlayWindow()
        }
        guard let cfg = config else {
            return
        }
        overlayWindow?.show(
            GridOverlayModel(state: state, aim: offersClickIntent ? aim : nil, intent: intentStrip()),
            config: cfg
        )
    }
}
