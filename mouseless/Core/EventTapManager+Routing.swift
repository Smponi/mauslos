import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Routing

/// The main-thread entry into the router: used when the tap is hosted on the main run loop (VIM opted in) and by
/// tests. Same router as the tap thread, plus the VIM stage, with effects applied before returning.
extension EventTapManager {
    func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let decision = routeOnMain(type: type, event: event)
        drainInputEffects()
        return decision == .consume ? nil : Unmanaged.passUnretained(event)
    }

    /// macOS disabled the tap: enable it again and tell the router. Returns false for other event types.
    @discardableResult
    func reenableTapIfNeeded(type: CGEventType) -> Bool {
        guard let reason = TapDisableReason(type) else {
            return false
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        router.tapWasDisabled(reason)
        drainInputEffects()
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

    var isSpecialMode: Bool {
        mode.isSpecial
    }

    func updateVector(
        _ vectors: inout [UInt16: CGVector],
        keyCode: UInt16,
        vector: CGVector,
        isKeyDown: Bool
    ) {
        if isKeyDown {
            vectors[keyCode] = vector
            startMotionIfNeeded()
        } else {
            vectors.removeValue(forKey: keyCode)
            if movementVectors.isEmpty, scrollVectors.isEmpty {
                stopMotion()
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

    // MARK: - Private

    private func routeOnMain(type: CGEventType, event: CGEvent) -> RoutingDecision {
        guard isRunning else {
            return .passThrough
        }
        guard !reenableTapIfNeeded(type: type) else {
            return .passThrough
        }
        if EventTapMasks.isMouse(type) {
            noteMouseInput(MouseInput(type: type, event: event))
            return .passThrough
        }
        guard let input = KeyInput(type: type, event: event) else {
            return .passThrough
        }
        if let decision = router.routePrefix(input) {
            return decision
        }
        // VIM reads main state (mode, controllers): bring main up to date with the prefix's effects first.
        drainInputEffects()
        synchronizeVIMController()
        if routeVIMEvent(input) == .consume {
            return .consume
        }
        return router.routeSuffix(input)
    }

    /// VIM runs only on the main-hosted tap: its state machine, leader timer and secure-focus cache are MainActor.
    /// Nil = continue routing.
    private func routeVIMEvent(_ input: KeyInput) -> RoutingDecision? {
        guard let vimController, settings.vimModeEnabled, !isSpecialMode else {
            return nil
        }
        if vimController.isActive && vimController.checkSecureFieldFocus() {
            vimController.enterInsert()
        }
        if input.isKey {
            let isKeyDown = input.kind == .keyDown
            return handleVIMResult(
                vimController.handleKeyEvent(keyCode: input.keyCode, flags: input.flags, isKeyDown: isKeyDown),
                keyCode: input.keyCode,
                isKeyDown: isKeyDown
            )
        }
        if case .insert = vimController.state {
            return nil
        }
        return .consume
    }

    private func handleVIMResult(_ result: VIMEventResult, keyCode: UInt16, isKeyDown: Bool) -> RoutingDecision? {
        switch result {
        case .consumed:
            return .consume
        case .passThrough:
            return nil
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
        case let .action(action):
            handleVIMAction(action)
        }
        return .consume
    }
}

// MARK: - EventTapMasks

nonisolated enum EventTapMasks {
    static func isMouse(_ type: CGEventType) -> Bool {
        switch type {
        case .scrollWheel,
             .leftMouseDown,
             .leftMouseUp,
             .leftMouseDragged,
             .rightMouseDown,
             .otherMouseDown: true
        default: false
        }
    }
}

extension TapDisableReason {
    nonisolated init?(_ type: CGEventType) {
        switch type {
        case .tapDisabledByTimeout: self = .timeout
        case .tapDisabledByUserInput: self = .userInput
        default: return nil
        }
    }
}
