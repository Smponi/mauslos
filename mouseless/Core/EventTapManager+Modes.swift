import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Modes

extension EventTapManager {
    func enterHintMode(inDragMode: Bool = false) {
        mode = .hint
        movementVectors.removeAll() // Stop movement
        stopTimer()

        // In drag mode, perform mouseDown at current cursor position first
        if inDragMode {
            mouseController.toggleDrag(modifiers: settings.dragModeModifierFlags)
        }

        hintController.activate(inDragMode: inDragMode)
    }

    func exitHintMode() {
        hintController.deactivate()
        mode = .inactive

        // VIM mode: respect exit target setting
        if let vimController, settings.vimModeEnabled {
            switch settings.vimModeConfig.exitModeTarget {
            case .normal:
                vimController.enterNormal()
            case .insert:
                vimController.enterInsert()
            }
        }
    }

    // MARK: - Grid Mode

    func enterGridMode(inDragMode: Bool = false) {
        mode = .grid
        movementVectors.removeAll()
        stopTimer()

        // In drag mode, perform mouseDown at current cursor position first
        if inDragMode {
            mouseController.toggleDrag(modifiers: settings.dragModeModifierFlags)
        }

        gridController.activate(inDragMode: inDragMode)
    }

    func exitGridMode() {
        gridController.deactivate()
        mode = .inactive

        // VIM mode: respect exit target setting
        if let vimController, settings.vimModeEnabled {
            switch settings.vimModeConfig.exitModeTarget {
            case .normal:
                vimController.enterNormal()
            case .insert:
                vimController.enterInsert()
            }
        }
    }

    // MARK: - Action Mode

    func enterActionMode() {
        mode = .action
        movementVectors.removeAll()
        stopTimer()
        actionController.activate()
    }

    func exitActionMode() {
        actionController.deactivate()
        mode = .inactive

        // VIM mode: respect exit target setting
        if let vimController, settings.vimModeEnabled {
            switch settings.vimModeConfig.exitModeTarget {
            case .normal:
                vimController.enterNormal()
            case .insert:
                vimController.enterInsert()
            }
        }
    }

    // MARK: - Scroll Mode

    func enterScrollMode() {
        mode = .scroll
        movementVectors.removeAll()
        scrollVectors.removeAll()
        stopTimer()
        mouseController.stopScrolling()
        scrollController.activate()
    }

    func exitScrollMode() {
        scrollVectors.removeAll()
        pendingG = false
        stopTimer()
        mouseController.stopScrolling()
        scrollController.deactivate()
        mode = .inactive

        // VIM mode: respect exit target setting
        if let vimController, settings.vimModeEnabled {
            switch settings.vimModeConfig.exitModeTarget {
            case .normal:
                vimController.enterNormal()
            case .insert:
                vimController.enterInsert()
            }
        }
    }
}
