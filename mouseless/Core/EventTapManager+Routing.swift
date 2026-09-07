import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Routing

extension EventTapManager {
    func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard isRunning else {
            return Unmanaged.passUnretained(event)
        }
        guard !reenableTapIfNeeded(type: type) else {
            return Unmanaged.passUnretained(event)
        }

        if type == .scrollWheel || type == .leftMouseDown || type == .leftMouseUp ||
            type == .leftMouseDragged || type == .rightMouseDown || type == .otherMouseDown {
            hintController.invalidatePreparation()
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        synchronizeVIMController()

        let vimDecision = routeVIMEvent(type: type, keyCode: keyCode, flags: flags)
        guard vimDecision == .continueRouting else {
            return vimDecision.output(for: event)
        }

        let modeDecision = routeSpecialMode(type: type, event: event, keyCode: keyCode, flags: flags)
        guard modeDecision == .continueRouting else {
            return modeDecision.output(for: event)
        }

        updateClassicMode(isModifierPressed: settings.activationModifiers.matches(flags))

        let commandDecision = routeCommandMode(type: type, keyCode: keyCode)
        guard commandDecision == .continueRouting else {
            return commandDecision.output(for: event)
        }

        let activeKeyDecision = routeInactiveActiveKey(type: type, keyCode: keyCode)
        guard activeKeyDecision == .continueRouting else {
            return activeKeyDecision.output(for: event)
        }

        return Unmanaged.passUnretained(event)
    }

    func reenableTapIfNeeded(type: CGEventType) -> Bool {
        guard type == .tapDisabledByTimeout || type == .tapDisabledByUserInput else {
            return false
        }
        cancelActiveInteraction(reason: .eventTapFailure)
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return true
    }

    func synchronizeVIMController(allowActivation: Bool = true) {
        guard settings.vimModeEnabled else {
            if let vimController, isVIMControllerActive {
                vimController.deactivate()
                drainingVIMControllers.append(vimController)
            }
            vimController = nil
            isVIMControllerActive = false
            return
        }

        if vimController == nil, let makeVIMController {
            vimController = makeVIMController()
            vimController?.delegate = self
        }
        if allowActivation, isRunning || eventTap != nil, !isVIMControllerActive, let vimController {
            vimController.activate()
            isVIMControllerActive = true
        }
    }

    func routeVIMEvent(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> EventRoutingDecision {
        guard let vimController, settings.vimModeEnabled, !isSpecialMode else {
            return .continueRouting
        }
        if vimController.isActive && vimController.checkSecureFieldFocus() {
            vimController.enterInsert()
        }
        if type == .keyDown || type == .keyUp {
            return handleVIMResult(
                vimController.handleKeyEvent(keyCode: keyCode, flags: flags, isKeyDown: type == .keyDown),
                keyCode: keyCode,
                isKeyDown: type == .keyDown
            )
        }
        if case .insert = vimController.state {
            return .continueRouting
        }
        return .consume
    }

    func handleVIMResult(
        _ result: VIMEventResult,
        keyCode: UInt16,
        isKeyDown: Bool
    )
        -> EventRoutingDecision {
        switch result {
        case .consumed:
            return .consume
        case .passThrough:
            return .continueRouting
        case .enterHint:
            enterHintMode(inDragMode: false)
        case .enterGrid:
            enterGridMode(inDragMode: false)
        case .enterAction:
            enterActionMode()
        case .enterHintDrag:
            enterHintMode(inDragMode: true)
        case .enterGridDrag:
            enterGridMode(inDragMode: true)
        case .enterScroll:
            enterScrollMode()
        case let .movement(vector):
            updateVector(&movementVectors, keyCode: keyCode, vector: vector, isKeyDown: isKeyDown)
        case let .scroll(vector):
            updateVector(&scrollVectors, keyCode: keyCode, vector: vector, isKeyDown: isKeyDown)
            if !isKeyDown, movementVectors.isEmpty, scrollVectors.isEmpty {
                mouseController.stopScrolling()
            }
        case let .action(action):
            handleVIMAction(action)
        }
        return .consume
    }

    func routeSpecialMode(
        type: CGEventType,
        event: CGEvent,
        keyCode: UInt16,
        flags: CGEventFlags
    )
        -> EventRoutingDecision {
        switch mode {
        case .hint:
            routeHintMode(type: type, event: event, keyCode: keyCode)
        case .grid:
            routeGridMode(type: type, keyCode: keyCode, flags: flags)
        case .action:
            routeActionMode(type: type, event: event, keyCode: keyCode, flags: flags)
        case .scroll:
            routeScrollMode(type: type, event: event, keyCode: keyCode, flags: flags)
        case .command,
             .inactive:
            .continueRouting
        }
    }

    func routeHintMode(type: CGEventType, event: CGEvent, keyCode: UInt16) -> EventRoutingDecision {
        guard type == .keyDown else {
            return .consume
        }
        if keyCode == 0x35 {
            exitHintMode(reason: .cancellation)
        } else if keyCode == 0x33 {
            _ = hintController.handleBackspace()
        } else if let char = firstCharacter(from: event), settings.hintCharacters.lowercased().contains(char) {
            _ = hintController.handleChar(char)
        }
        return .consume
    }

    func routeGridMode(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> EventRoutingDecision {
        if gridController.allowsMovement,
           let action = settings.action(for: keyCode),
           let vector = movementVector(for: action) {
            updateVector(&movementVectors, keyCode: keyCode, vector: vector, isKeyDown: type == .keyDown)
            return .consume
        }
        guard type == .keyDown else {
            return .consume
        }
        if keyCode == 0x35 {
            exitGridMode(reason: .cancellation)
        } else if keyCode == 0x33 {
            _ = gridController.handleBackspace()
        } else {
            _ = gridController.handleKeyCode(keyCode, modifiers: flags)
        }
        return .consume
    }

    func routeActionMode(
        type: CGEventType,
        event: CGEvent,
        keyCode: UInt16,
        flags: CGEventFlags
    )
        -> EventRoutingDecision {
        guard type == .keyDown else {
            return .consume
        }
        let hasCommand = flags.contains(.maskCommand)
        if actionController.handleKeyCode(keyCode, flags: flags) {
            return .consume
        }
        if handleActionModeCommand(keyCode: keyCode, event: event, hasCommand: hasCommand) {
            return .consume
        }
        if !hasCommand, let chars = NSEvent(cgEvent: event)?.characters, !chars.isEmpty {
            actionController.appendToQuery(chars)
        }
        return .consume
    }

    func handleActionModeCommand(keyCode: UInt16, event _: CGEvent, hasCommand: Bool) -> Bool {
        if hasCommand && keyCode == 0x00 {
            actionController.clearQuery()
            return true
        }
        if hasCommand && keyCode == 0x09 {
            if let clipboard = NSPasteboard.general.string(forType: .string) {
                let firstLine = clipboard.components(separatedBy: .newlines).first ?? clipboard
                actionController.appendToQuery(firstLine.trimmingCharacters(in: .whitespaces))
            }
            return true
        }
        if hasCommand && keyCode == 0x33 {
            actionController.clearQuery()
            return true
        }
        if keyCode == 0x33 {
            actionController.handleBackspace()
            return true
        }
        return hasCommand
    }

    func routeScrollMode(
        type: CGEventType,
        event: CGEvent,
        keyCode: UInt16,
        flags: CGEventFlags
    )
        -> EventRoutingDecision {
        if type == .keyUp, scrollVectors[keyCode] != nil {
            scrollVectors.removeValue(forKey: keyCode)
            if scrollVectors.isEmpty {
                stopTimer()
                mouseController.stopScrolling()
            }
            return .consume
        }
        guard type == .keyDown else {
            return .consume
        }
        if handleScrollModeExitKey(keyCode) ||
            handleScrollTargetKey(keyCode: keyCode, flags: flags) ||
            handleScrollSelectionKey(event: event, keyCode: keyCode) {
            return .consume
        }
        return .consume
    }

    func handleScrollModeExitKey(_ keyCode: UInt16) -> Bool {
        guard keyCode == 0x35 || keyCode == 0x31 || keyCode == 0x24 else {
            return false
        }
        pendingG = false
        exitScrollMode()
        return true
    }

    func handleScrollTargetKey(keyCode: UInt16, flags: CGEventFlags) -> Bool {
        guard let targetPoint = scrollController.scrollTargetPoint else {
            return false
        }
        if handleScrollJumpKey(keyCode: keyCode, flags: flags, targetPoint: targetPoint) {
            return true
        }
        if let vector = scrollVectorForScrollMode(keyCode: keyCode) {
            scrollVectors[keyCode] = vector
            startTimerIfNeeded()
            return true
        }
        if let action = settings.action(for: keyCode), let vector = scrollVector(for: action) {
            scrollVectors[keyCode] = vector
            startTimerIfNeeded()
            return true
        }
        return false
    }

    func handleScrollJumpKey(keyCode: UInt16, flags: CGEventFlags, targetPoint: CGPoint) -> Bool {
        let hasShift = flags.contains(.maskShift)
        if keyCode == 0x05, hasShift {
            pendingG = false
            mouseController.scrollBurstAt(dy: -50_000, location: targetPoint)
            return true
        }
        if keyCode == 0x05 {
            let now = CACurrentMediaTime()
            if pendingG && (now - pendingGTime) < 0.5 {
                pendingG = false
                mouseController.scrollBurstAt(dy: 50_000, location: targetPoint)
            } else {
                pendingG = true
                pendingGTime = now
            }
            return true
        }
        pendingG = false
        if keyCode == 0x02 {
            mouseController.scrollBurstAt(dy: -500, location: targetPoint)
            return true
        }
        if keyCode == 0x20 {
            mouseController.scrollBurstAt(dy: 500, location: targetPoint)
            return true
        }
        return false
    }

    func handleScrollSelectionKey(event: CGEvent, keyCode: UInt16) -> Bool {
        if keyCode == 0x33 {
            return scrollController.handleBackspace()
        }
        guard let char = firstCharacter(from: event), settings.hintCharacters.lowercased().contains(char) else {
            return false
        }
        return scrollController.handleChar(char)
    }

    func updateClassicMode(isModifierPressed: Bool) {
        mode = isModifierPressed ? .command : .inactive
    }

    func routeCommandMode(type: CGEventType, keyCode: UInt16) -> EventRoutingDecision {
        guard mode == .command else {
            return .continueRouting
        }
        guard type == .keyDown || type == .keyUp else {
            return .passThrough
        }
        guard let action = settings.action(for: keyCode) else {
            return .continueRouting
        }
        if type == .keyDown {
            handleKeyDown(action: action, keyCode: keyCode)
        } else {
            handleKeyUp(action: action, keyCode: keyCode)
        }
        return .consume
    }

    func routeInactiveActiveKey(type: CGEventType, keyCode: UInt16) -> EventRoutingDecision {
        guard mode == .inactive, movementVectors[keyCode] != nil || scrollVectors[keyCode] != nil else {
            return .continueRouting
        }
        if type == .keyUp, let action = settings.action(for: keyCode) {
            handleKeyUp(action: action, keyCode: keyCode)
        }
        return .consume
    }

    var isSpecialMode: Bool {
        mode == .hint || mode == .grid || mode == .action || mode == .scroll
    }

    func firstCharacter(from event: CGEvent) -> Character? {
        NSEvent(cgEvent: event)?.characters?.lowercased().first
    }

    func updateVector(
        _ vectors: inout [UInt16: CGVector],
        keyCode: UInt16,
        vector: CGVector,
        isKeyDown: Bool
    ) {
        if isKeyDown {
            vectors[keyCode] = vector
            startTimerIfNeeded()
        } else {
            vectors.removeValue(forKey: keyCode)
            if movementVectors.isEmpty, scrollVectors.isEmpty {
                stopTimer()
            }
        }
    }

    func movementVector(for action: MouseAction) -> CGVector? {
        switch action {
        case .moveUp:
            CGVector(dx: 0, dy: -1)
        case .moveDown:
            CGVector(dx: 0, dy: 1)
        case .moveLeft:
            CGVector(dx: -1, dy: 0)
        case .moveRight:
            CGVector(dx: 1, dy: 0)
        default:
            nil
        }
    }

    func scrollVector(for action: MouseAction) -> CGVector? {
        switch action {
        case .scrollUp:
            CGVector(dx: 0, dy: -1)
        case .scrollDown:
            CGVector(dx: 0, dy: 1)
        case .scrollLeft:
            CGVector(dx: -1, dy: 0)
        case .scrollRight:
            CGVector(dx: 1, dy: 0)
        default:
            nil
        }
    }

    func scrollVectorForScrollMode(keyCode: UInt16) -> CGVector? {
        switch keyCode {
        case 0x26:
            CGVector(dx: 0, dy: -1)
        case 0x28:
            CGVector(dx: 0, dy: 1)
        case 0x04:
            CGVector(dx: 1, dy: 0)
        case 0x25:
            CGVector(dx: -1, dy: 0)
        default:
            nil
        }
    }
}
