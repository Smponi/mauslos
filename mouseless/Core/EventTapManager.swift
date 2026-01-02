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
    private var pressedMovementKeys: Set<UInt16> = []
    private var pressedScrollKeys: Set<UInt16> = []
    private var keyRepeatTimer: Timer?
    
    // Dependencies
    private let hintController = HintModeController()
    private let gridController = GridModeController()
    private let settings = UserSettings.shared
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    var isRunning = false
    private let onActionExecuted: ((String, UInt16) -> Void)?
    init(
        onActionExecuted: ((String, UInt16) -> Void)? = nil
    ) {
        self.onActionExecuted = onActionExecuted
        hintController.delegate = self
        gridController.delegate = self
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
            let targetModifier = UserSettings.shared.selectedModifier.flag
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
                    if UserSettings.shared.hintCharacters.lowercased().contains(char) {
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
                    case .moveUp, .moveDown, .moveLeft, .moveRight:
                        if type == .keyDown {
                            pressedMovementKeys.insert(keyCode)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            pressedMovementKeys.remove(keyCode)
                            if pressedMovementKeys.isEmpty { stopTimer() }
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
            pressedMovementKeys.removeAll()
            pressedScrollKeys.removeAll()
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
        case .moveUp, .moveDown, .moveLeft, .moveRight:
                pressedMovementKeys.insert(keyCode)
            startTimerIfNeeded()
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight:
            pressedScrollKeys.insert(keyCode)
            startTimerIfNeeded()
        case .click: MouseController.shared.click()
        case .rightClick: MouseController.shared.rightClick()
        case .doubleClick: MouseController.shared.doubleClick()
        case .dragToggle: MouseController.shared.toggleDrag()
        case .hintMode:
            enterHintMode()
        case .gridMode:
            enterGridMode()
        }
    }

    private func handleKeyUp(action: MouseAction, keyCode: UInt16) {
        pressedMovementKeys.remove(keyCode)
        pressedScrollKeys.remove(keyCode)
        
        if pressedMovementKeys.isEmpty && pressedScrollKeys.isEmpty {
            stopTimer()
        }
    }
    
    // MARK: - Loop
    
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
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        
        // Summiere alle gedrückten Richtungstasten
        for code in pressedMovementKeys {
            guard let action = settings.action(for: code) else { continue }
            switch action {
            case .moveLeft: dx -= 1
            case .moveRight: dx += 1
            case .moveUp: dy -= 1
            case .moveDown: dy += 1
            default: break
            }
        }
        
        // Scroll Vector
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for code in pressedScrollKeys {
            guard let action = settings.action(for: code) else { continue }
            switch action {
            case .scrollLeft: sx += 1 // Scroll ist oft invertiert je nach Setting, hier Standard
            case .scrollRight: sx -= 1
            case .scrollUp: sy += 1
            case .scrollDown: sy -= 1
            default: break
            }
        }
        
        let mouse = MouseController.shared
        if dx != 0 || dy != 0 {
            // Speed Modifier könnte hier via Shift noch rein (CGEventFlags prüfen)
            mouse.move(vector: CGVector(dx: dx, dy: dy))
            self.onActionExecuted?("Move", 0)
        }
        
        if sx != 0 || sy != 0 {
            mouse.scroll(vector: CGVector(dx: sx, dy: sy))
            self.onActionExecuted?("Scroll", 0)
        }
        
        
    }
    
    // MARK: - Hint Mode
    
    private func enterHintMode() {
        mode = .hint
        pressedMovementKeys.removeAll() // Bewegung stoppen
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
        pressedMovementKeys.removeAll()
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
        MouseController.shared.moveTo(point)
        // Kurz warten damit UI update durch ist, dann click
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            MouseController.shared.click()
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
        MouseController.shared.moveTo(point)
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        MouseController.shared.moveTo(point)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            switch action {
            case .leftClick:
                MouseController.shared.click()
            case .rightClick:
                MouseController.shared.rightClick()
            }
            self.exitGridMode()
        }
    }

    func gridModeDidClick(action: GridClickAction) {
        print("gridModeDidClick called")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            switch action {
            case .leftClick:
                    print("LEFT CLICK")
                MouseController.shared.click()
            case .rightClick:
                    print("RIGHT CLICK")
                MouseController.shared.rightClick()
            }
            self.exitGridMode()
        }
    }

    func gridModeDidCancel() {
        exitGridMode()
    }
}
