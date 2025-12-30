import Cocoa
import CoreGraphics

class EventTapManager {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var keyRepeatTimer: Timer?
    private var activeAction: KeyBindings.Action = .none
    
    private let activationModifier: CGEventFlags = .maskAlternate
    private let onActiveStateChange: (Bool) -> Void
    private let onActionExecuted: ((String, UInt16) -> Void)?
    
    private(set) var isRunning = false
    private var isMouselessActive = false
    
    // Hint Mode
    private let hintModeController = HintModeController()
    
    init(
        onActiveStateChange: @escaping (Bool) -> Void,
        onActionExecuted: ((String, UInt16) -> Void)? = nil
    ) {
        self.onActiveStateChange = onActiveStateChange
        self.onActionExecuted = onActionExecuted
        
        hintModeController.delegate = self
    }
    
    func start() {
        let eventMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)
        
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { proxy, type, event, refcon in
                let manager = Unmanaged<EventTapManager>.fromOpaque(refcon!).takeUnretainedValue()
                return manager.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        
        guard let tap = eventTap else {
            print("❌ Failed to create event tap!")
            return
        }
        
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        
        isRunning = true
        print("✅ Event tap started")
    }
    
    func stop() {
        hintModeController.deactivate()
        
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
        stopKeyRepeat()
    }
    
    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        
        let flags = event.flags
        let modifierActive = flags.contains(activationModifier)
        
        // Modifier state change
        if modifierActive != isMouselessActive {
            isMouselessActive = modifierActive
            onActiveStateChange(modifierActive)
            
            if !modifierActive {
                stopKeyRepeat()
                hintModeController.deactivate()
            }
        }
        
        guard isMouselessActive else {
            return Unmanaged.passUnretained(event)
        }
        
        // Key Events
        if type == .keyDown {
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            
            // Hint Mode aktiv? Keys dorthin leiten
            if hintModeController.isActive {
                if hintModeController.handleKey(keyCode) {
                    return nil
                }
            }
            
            let withShift = flags.contains(.maskShift)
            let action = KeyBindings.action(for: keyCode, withShift: withShift)
            
            if action != .none {
                executeAction(action)
                startKeyRepeat(action: action)
                
                DispatchQueue.main.async {
                    self.onActionExecuted?(String(describing: action), keyCode)
                }
                return nil
            }
        }
        
        if type == .keyUp {
            stopKeyRepeat()
        }
        
        return Unmanaged.passUnretained(event)
    }
    
    private func executeAction(_ action: KeyBindings.Action) {
        let mouse = MouseController.shared
        
        switch action {
        case .moveUp, .moveDown, .moveLeft, .moveRight,
             .moveUpFast, .moveDownFast, .moveLeftFast, .moveRightFast:
            mouse.move(direction: action)
            
        case .click:
            mouse.click()
            
        case .rightClick:
            mouse.rightClick()
            
        case .doubleClick:
            mouse.doubleClick()
            
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight:
            mouse.scroll(direction: action)
            
        case .dragToggle:
            mouse.toggleDrag()
            
        case .hintMode:
            hintModeController.activate()
            
        case .escape:
            hintModeController.deactivate()
            
        case .none:
            break
        }
    }
    
    private func startKeyRepeat(action: KeyBindings.Action) {
        guard isContinuousAction(action) else { return }
        
        stopKeyRepeat()
        activeAction = action
        
        keyRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { [weak self] _ in
            self?.executeAction(action)
        }
    }
    
    private func stopKeyRepeat() {
        keyRepeatTimer?.invalidate()
        keyRepeatTimer = nil
        activeAction = .none
    }
    
    private func isContinuousAction(_ action: KeyBindings.Action) -> Bool {
        switch action {
        case .moveUp, .moveDown, .moveLeft, .moveRight,
             .moveUpFast, .moveDownFast, .moveLeftFast, .moveRightFast,
             .scrollUp, .scrollDown, .scrollLeft, .scrollRight:
            return true
        default:
            return false
        }
    }
}

// MARK: - HintModeDelegate

extension EventTapManager: HintModeDelegate {
    func hintModeDidSelectElement(at point: CGPoint) {
        print("🎯 Clicking at \(point)")
        MouseController.shared.moveTo(point)
        
        // Kurz warten, dann klicken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            MouseController.shared.click()
        }
    }
    
    func hintModeDidCancel() {
        print("🎯 Hint mode cancelled")
    }
}
