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
            mouseController.performClick(
                button: clickConfig.mouseButton,
                clickType: clickConfig.clickType,
                modifiers: clickConfig.modifierFlags
            )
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
            startTimerIfNeeded()
            return true
        }
        if let vector = scrollVector(for: action) {
            scrollVectors[keyCode] = vector
            startTimerIfNeeded()
            return true
        }
        return false
    }

    func handleDiscreteAction(_ action: MouseAction) {
        switch action {
        case .click:
            mouseController.click(modifiers: [])
        case .rightClick: mouseController.rightClick(modifiers: [])
        case .doubleClick: mouseController.doubleClick(modifiers: [])
        case .dragToggle: mouseController.toggleDrag(modifiers: [])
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

    func handleKeyUp(action _: MouseAction, keyCode: UInt16) {
        movementVectors.removeValue(forKey: keyCode)
        scrollVectors.removeValue(forKey: keyCode)

        if movementVectors.isEmpty, scrollVectors.isEmpty {
            stopTimer()
            mouseController.stopScrolling()
        }
    }

    // MARK: - Lo

    func startTimerIfNeeded() {
        guard displayTimer == nil else {
            return
        }

        // Use DispatchSourceTimer for energy-efficient movement loop
        // - Runs on main queue for UI safety
        // - 16ms interval (~60 FPS) with 8ms leeway for timer coalescing
        // - Suspends automatically when cancelled
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(16),
            leeway: .milliseconds(8) // Allow OS to coalesce timers
        )
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        timer.resume()
        displayTimer = timer
    }

    func stopTimer() {
        displayTimer?.cancel()
        displayTimer = nil
    }

    func tick() {
        // Sum cached movement vectors (no settings lookup needed)
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        for vector in movementVectors.values {
            dx += vector.dx
            dy += vector.dy
        }

        // Sum cached scroll vectors
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for vector in scrollVectors.values {
            sx += vector.dx
            sy += vector.dy
        }

        // Execute movement - no callback here to avoid 60x/sec UI updates
        if dx != 0 || dy != 0 {
            mouseController.move(vector: CGVector(dx: dx, dy: dy), speedMultiplier: 1.0)
        }

        if sx != 0 || sy != 0 {
            if let targetPoint = scrollController.scrollTargetPoint, mode == .scroll {
                mouseController.scrollAt(vector: CGVector(dx: sx, dy: sy), location: targetPoint)
            } else {
                mouseController.scroll(vector: CGVector(dx: sx, dy: sy))
            }
        }
    }

    // MARK: - VIM Actions

    func handleVIMAction(_ action: VIMAction) {
        switch action {
        case .click:
            mouseController.click(modifiers: [])
        case .rightClick:
            mouseController.rightClick(modifiers: [])
        case .doubleClick:
            mouseController.doubleClick(modifiers: [])
        case .scrollUp:
            mouseController.scroll(vector: CGVector(dx: 0, dy: -1))
        case .scrollDown:
            mouseController.scroll(vector: CGVector(dx: 0, dy: 1))
        case .scrollLeft:
            mouseController.scroll(vector: CGVector(dx: -1, dy: 0))
        case .scrollRight:
            mouseController.scroll(vector: CGVector(dx: 1, dy: 0))
        case .dragToggle:
            mouseController.toggleDrag(modifiers: [])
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

    // MARK: - Hint Mode
}
