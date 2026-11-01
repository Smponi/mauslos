import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Actions

extension EventTapManager {
    func handleKeyDown(action: MouseAction, keyCode: UInt16) {
        DispatchQueue.main.async {
            self.onActionExecuted?(action.label, keyCode)
        }

        // Check for custom click config FIRST
        if let clickConfig = settings.modeClickConfig.normalMode[keyCode] {
            mouseController.click(MouseClick(clickConfig), at: nil)
            return
        }

        if handleContinuousAction(action, keyCode: keyCode) {
            return
        }
        handleDiscreteAction(action)
    }

    func handleContinuousAction(_ action: MouseAction, keyCode: UInt16) -> Bool {
        if let vector = movementVector(for: action) {
            movementVectors[keyCode] = vector
            startMotionIfNeeded()
            return true
        }
        if let vector = scrollVector(for: action) {
            scrollVectors[keyCode] = vector
            startMotionIfNeeded()
            return true
        }
        return false
    }

    func handleDiscreteAction(_ action: MouseAction) {
        switch action {
        case .click: mouseController.click(.left, at: nil)
        case .rightClick: mouseController.click(.right, at: nil)
        case .doubleClick: mouseController.click(.double, at: nil)
        case .dragToggle: handleDragCommand(modifiers: [])
        case .hintMode:
            guard settings.hintModeEnabled else {
                return
            }
            enterHintMode(inDragMode: false)
        case .gridMode:
            guard settings.gridModeEnabled else {
                return
            }
            enterGridMode(inDragMode: false)
        case .hintModeDrag:
            guard settings.hintModeEnabled else {
                return
            }
            enterHintMode(inDragMode: true)
        case .gridModeDrag:
            guard settings.gridModeEnabled else {
                return
            }
            enterGridMode(inDragMode: true)
        case .actionMode:
            guard settings.actionModeEnabled else {
                return
            }
            enterActionMode()
        case .scrollMode:
            guard settings.scrollModeEnabled else {
                return
            }
            enterScrollMode()
        case .moveUp,
             .moveDown,
             .moveLeft,
             .moveRight,
             .scrollUp,
             .scrollDown,
             .scrollLeft,
             .scrollRight:
            break
        }
    }

    // MARK: - VIM Actions

    func handleVIMAction(_ action: VIMAction) {
        switch action {
        case .click:
            mouseController.click(.left, at: nil)
        case .rightClick:
            mouseController.click(.right, at: nil)
        case .doubleClick:
            mouseController.click(.double, at: nil)
        case .scrollUp:
            scrollOneStep(CGVector(dx: 0, dy: -1))
        case .scrollDown:
            scrollOneStep(CGVector(dx: 0, dy: 1))
        case .scrollLeft:
            scrollOneStep(CGVector(dx: -1, dy: 0))
        case .scrollRight:
            scrollOneStep(CGVector(dx: 1, dy: 0))
        case .dragToggle:
            handleDragCommand(modifiers: [])
        case .hintMode:
            guard settings.hintModeEnabled else {
                return
            }
            enterHintMode(inDragMode: false)
        case .gridMode:
            guard settings.gridModeEnabled else {
                return
            }
            enterGridMode(inDragMode: false)
        case .hintModeDrag:
            guard settings.hintModeEnabled else {
                return
            }
            enterHintMode(inDragMode: true)
        case .gridModeDrag:
            guard settings.gridModeEnabled else {
                return
            }
            enterGridMode(inDragMode: true)
        case .actionMode:
            guard settings.actionModeEnabled else {
                return
            }
            enterActionMode()
        case .scrollMode:
            guard settings.scrollModeEnabled else {
                return
            }
            enterScrollMode()
        case .enterInsert:
            vimController?.enterInsert()
        }
    }
}
