import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Modes

extension EventTapManager {
    func enterHintMode(inDragMode: Bool = false) {
        withModeTransaction {
            prepareForModeEntry()
            mode = .hint
            movementVectors.removeAll() // Stop movement
            stopMotion()

            if inDragMode {
                interactionSession.beginDrag(
                    at: mouseController.currentPosition,
                    modifiers: settings.dragModeModifierFlags
                )
            }

            hintController.activate()
        }
    }

    func exitHintMode(reason: InteractionSession.CleanupReason = .normalCompletion) {
        withModeTransaction {
            hintController.deactivate()
            mode = .inactive
            interactionSession.cleanup(reason: reason)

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

    // MARK: - Grid Mode

    func enterGridMode(inDragMode: Bool = false) {
        withModeTransaction {
            prepareForModeEntry()
            mode = .grid
            movementVectors.removeAll()
            stopMotion()

            if inDragMode {
                interactionSession.beginDrag(
                    at: mouseController.currentPosition,
                    modifiers: settings.dragModeModifierFlags
                )
            }

            gridController.activate()
        }
    }

    func exitGridMode(reason: InteractionSession.CleanupReason = .normalCompletion) {
        withModeTransaction {
            gridController.deactivate()
            mode = .inactive
            hintController.resumePreparation()
            interactionSession.cleanup(reason: reason)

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

    // MARK: - Action Mode

    func enterActionMode() {
        withModeTransaction {
            prepareForModeEntry()
            mode = .action
            movementVectors.removeAll()
            stopMotion()
            actionController.activate()
        }
    }

    func exitActionMode() {
        withModeTransaction {
            actionController.deactivate()
            mode = .inactive
            hintController.resumePreparation()
            interactionSession.cleanup(reason: .normalCompletion)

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

    // MARK: - Scroll Mode

    func enterScrollMode() {
        withModeTransaction {
            prepareForModeEntry()
            mode = .scroll
            movementVectors.removeAll()
            scrollVectors.removeAll()
            stopMotion()
            scrollController.activate()
        }
    }

    func exitScrollMode() {
        withModeTransaction {
            scrollVectors.removeAll()
            pendingG = false
            stopMotion()
            scrollController.deactivate()
            mode = .inactive
            hintController.resumePreparation()
            interactionSession.cleanup(reason: .normalCompletion)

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

    func cancelActiveInteraction(reason: InteractionSession.CleanupReason) {
        withModeTransaction {
            deactivateCurrentMode()
            if reason != .incompatibleModeChange {
                hintController.resumePreparation()
            }
            movementVectors.removeAll()
            scrollVectors.removeAll()
            pendingG = false
            stopMotion()
            interactionSession.cleanup(reason: reason)
        }
    }

    private func prepareForModeEntry() {
        cancelActiveInteraction(reason: .incompatibleModeChange)
        hintController.pausePreparation()
    }

    private func deactivateCurrentMode() {
        switch mode {
        case .hint:
            hintController.deactivate()
        case .grid:
            gridController.deactivate()
        case .action:
            actionController.deactivate()
        case .scroll:
            scrollController.deactivate()
        case .command,
             .inactive:
            break
        }
        mode = .inactive
    }
}
