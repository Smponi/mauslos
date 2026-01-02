import Cocoa
import CoreGraphics

class EventTapManager {
    // States
    private enum AppMode {
        case inactive
        case command      // Modifier gehalten
        case hint         // Hint Mode aktiv (Modifier egal)
        case grid         // Grid Mode aktiv
    }
    
    private var mode: AppMode = .inactive
    // Cached action vectors for pressed keys (avoids lookup in 60fps tick)
    private var movementVectors: [UInt16: CGVector] = [:]
    private var scrollVectors: [UInt16: CGVector] = [:]
    private var keyRepeatTimer: Timer?

    // Injected dependencies
    private let mouseController: MouseControlling
    private let settings: SettingsProviding
    private let hintController: HintModeControlling
    private let gridController: GridModeControlling

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    var isRunning = false
    private let onActionExecuted: ((String, UInt16) -> Void)?

    /// Production initializer with default dependencies
    convenience init(onActionExecuted: ((String, UInt16) -> Void)? = nil) {
        self.init(
            mouseController: MouseController.shared,
            settings: UserSettings.shared,
            hintController: HintModeController(),
            gridController: GridModeController(),
            onActionExecuted: onActionExecuted
        )
    }

    /// Full DI initializer for testing
    init(
        mouseController: MouseControlling,
        settings: SettingsProviding,
        hintController: HintModeControlling,
        gridController: GridModeControlling,
        onActionExecuted: ((String, UInt16) -> Void)? = nil
    ) {
        self.mouseController = mouseController
        self.settings = settings
        self.hintController = hintController
        self.gridController = gridController
        self.onActionExecuted = onActionExecuted

        self.hintController.delegate = self
        self.gridController.delegate = self
    }
    
    func start() {
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: eventMask, callback: { proxy, type, event, refcon in
            return Unmanaged<EventTapManager>.fromOpaque(refcon!).takeUnretainedValue().handleEvent(type: type, event: event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        
        guard let tap = eventTap else { return }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
    }
    
    func stop() {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes) }
        eventTap = nil; runLoopSource = nil; isRunning = false
        stopTimer()
    }
    
    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        
        let flags = event.flags
        // HOLT DEN AKTUELLEN MODIFIER AUS DEN SETTINGS
            let targetModifier = settings.selectedModifier.flag
            let isModifierPressed = flags.contains(targetModifier)
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        
        // 1. STATE MANAGEMENT
        // Wenn Hint Mode aktiv ist, bleibt er aktiv, bis ESC oder Klick
        if mode == .hint {
            if type == .keyDown {
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                
                // Escape beendet immer
                if keyCode == 0x35 {
                    exitHintMode()
                    return nil
                }
                
                // 2. BACKSPACE (0x33) -> Zeichen löschen
                if keyCode == 0x33 {
                    if hintController.handleBackspace() {
                        return nil
                    }
                }
                
                // NUTZE NSEvent UM DEN ECHTEN BUCHSTABEN ZU ERHALTEN
                if let nsEvent = NSEvent(cgEvent: event),
                   let chars = nsEvent.characters?.lowercased(),
                   let char = chars.first {
                    
                    // Prüfen ob das Zeichen in unseren erlaubten Hint-Characters ist
                    if settings.hintCharacters.lowercased().contains(char) {
                        if hintController.handleChar(char) {
                            return nil
                        }
                    }
                }
            }
            return nil // In Hint-Mode alle anderen Keys blockieren
        }

        // Grid Mode handling
        if mode == .grid {
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

            // Allow movement when cell is selected
            if gridController.allowsMovement {
                if let action = settings.action(for: keyCode) {
                    switch action {
                    case .moveUp:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: 0, dy: -1)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty { stopTimer() }
                        }
                        return nil
                    case .moveDown:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: 0, dy: 1)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty { stopTimer() }
                        }
                        return nil
                    case .moveLeft:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: -1, dy: 0)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty { stopTimer() }
                        }
                        return nil
                    case .moveRight:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: 1, dy: 0)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty { stopTimer() }
                        }
                        return nil
                    default:
                        break
                    }
                }
            }

            if type == .keyDown {
                // Escape exits grid mode
                if keyCode == 0x35 {
                    exitGridMode()
                    return nil
                }

                // Backspace goes back one step
                if keyCode == 0x33 {
                    if gridController.handleBackspace() {
                        return nil
                    }
                }

                // Handle grid key (column/cell selection or action)
                if gridController.handleKeyCode(keyCode, modifiers: flags) {
                    return nil
                }
            }
            return nil // Block all other keys in grid mode
        }

        // Check activation modifier für Command Mode
        let wasCommand = (mode == .command)
        if isModifierPressed {
            mode = .command
        } else {
            mode = .inactive
        }
        
        // Wenn wir den Command Mode verlassen, Timer stoppen und Keys leeren
        if wasCommand && mode == .inactive {
            movementVectors.removeAll()
            scrollVectors.removeAll()
            stopTimer()
        }
        
        // 2. COMMAND HANDLING
        if mode == .command {
            // Nur KeyDown/KeyUp interessiert uns hier
            if type != .keyDown && type != .keyUp { return Unmanaged.passUnretained(event) }
            
            // Check mapping
            if let action = settings.action(for: keyCode) {
                if type == .keyDown {
                    handleKeyDown(action: action, keyCode: keyCode)
                } else {
                    handleKeyUp(action: action, keyCode: keyCode)
                }
                return nil // Konsumiere Event
            }
        }
        
        return Unmanaged.passUnretained(event)
    }
    
    private func handleKeyDown(action: MouseAction, keyCode: UInt16) {
        DispatchQueue.main.async {
            self.onActionExecuted?(action.label, keyCode)
        }
        switch action {
        case .moveUp:
            movementVectors[keyCode] = CGVector(dx: 0, dy: -1)
            startTimerIfNeeded()
        case .moveDown:
            movementVectors[keyCode] = CGVector(dx: 0, dy: 1)
            startTimerIfNeeded()
        case .moveLeft:
            movementVectors[keyCode] = CGVector(dx: -1, dy: 0)
            startTimerIfNeeded()
        case .moveRight:
            movementVectors[keyCode] = CGVector(dx: 1, dy: 0)
            startTimerIfNeeded()
        case .scrollUp:
            scrollVectors[keyCode] = CGVector(dx: 0, dy: 1)
            startTimerIfNeeded()
        case .scrollDown:
            scrollVectors[keyCode] = CGVector(dx: 0, dy: -1)
            startTimerIfNeeded()
        case .scrollLeft:
            scrollVectors[keyCode] = CGVector(dx: 1, dy: 0)
            startTimerIfNeeded()
        case .scrollRight:
            scrollVectors[keyCode] = CGVector(dx: -1, dy: 0)
            startTimerIfNeeded()
        case .click: mouseController.click()
        case .rightClick: mouseController.rightClick()
        case .doubleClick: mouseController.doubleClick()
        case .dragToggle: mouseController.toggleDrag()
        case .hintMode:
            enterHintMode()
        case .gridMode:
            enterGridMode()
        }
    }

    private func handleKeyUp(action: MouseAction, keyCode: UInt16) {
        movementVectors.removeValue(forKey: keyCode)
        scrollVectors.removeValue(forKey: keyCode)

        if movementVectors.isEmpty && scrollVectors.isEmpty {
            stopTimer()
        }
    }
    
    // MARK: - Lo
    
    private func startTimerIfNeeded() {
        guard keyRepeatTimer == nil else { return }
        // 60 FPS Loop
        keyRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }
    
    private func stopTimer() {
        keyRepeatTimer?.invalidate()
        keyRepeatTimer = nil
    }
    
    private func tick() {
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

        if dx != 0 || dy != 0 {
            mouseController.move(vector: CGVector(dx: dx, dy: dy), speedMultiplier: 1.0)
            onActionExecuted?("Move", 0)
        }

        if sx != 0 || sy != 0 {
            mouseController.scroll(vector: CGVector(dx: sx, dy: sy))
            onActionExecuted?("Scroll", 0)
        }
    }
    
    // MARK: - Hint Mode
    
    private func enterHintMode() {
        mode = .hint
        movementVectors.removeAll() // Bewegung stoppen
        stopTimer()
        hintController.activate()
    }
    
    private func exitHintMode() {
        hintController.deactivate()
        mode = .inactive // Zurück zu inactive (User muss Modifier neu drücken für Command)
    }

    // MARK: - Grid Mode

    private func enterGridMode() {
        mode = .grid
        movementVectors.removeAll()
        stopTimer()
        gridController.activate()
    }

    private func exitGridMode() {
        gridController.deactivate()
        mode = .inactive
    }
}

// Delegate Conformance für EventTapManager
extension EventTapManager: HintModeDelegate {
    func hintModeDidSelectElement(at point: CGPoint) {
        mouseController.moveTo(point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.mouseController.click()
            self.exitHintMode()
        }
    }
    
    func hintModeDidCancel() {
        exitHintMode()
    }
}

// Grid Mode Delegate Conformance
extension EventTapManager: GridModeDelegate {
    func gridModeDidMoveCursor(to point: CGPoint) {
        mouseController.moveTo(point)
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        mouseController.moveTo(point)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            switch action {
            case .leftClick:
                mouseController.click()
            case .rightClick:
                mouseController.rightClick()
            }
            exitGridMode()
        }
    }

    func gridModeDidClick(action: GridClickAction) {
        logDebug(.gridMode, "didClick: \(action)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            switch action {
            case .leftClick:
                logDebug(.mouse, "Click: left")
                mouseController.click()
            case .rightClick:
                logDebug(.mouse, "Click: right")
                mouseController.rightClick()
            }
            exitGridMode()
        }
    }

    func gridModeDidCancel() {
        exitGridMode()
    }
}
