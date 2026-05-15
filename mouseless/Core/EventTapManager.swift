import Cocoa
import CoreGraphics

// MARK: - EventTapManager

class EventTapManager {
    // MARK: - Lifecycle

    /// Production initializer with default dependencies
    convenience init(onActionExecuted: ((String, UInt16) -> Void)? = nil) {
        let settings = UserSettings.shared
        let vimController = settings.vimModeEnabled ? VIMModeController(settings: settings) : nil

        self.init(
            mouseController: MouseController.shared,
            settings: settings,
            hintController: HintModeController(),
            gridController: GridModeController(),
            vimController: vimController,
            actionController: ActionModeController(),
            onActionExecuted: onActionExecuted
        )
    }

    /// Full DI initializer for testing
    init(
        mouseController: MouseControlling,
        settings: SettingsProviding,
        hintController: HintModeControlling,
        gridController: GridModeControlling,
        vimController: VIMModeControlling? = nil,
        actionController: ActionModeControlling,
        scrollController: ScrollModeControlling? = nil,
        onActionExecuted: ((String, UInt16) -> Void)? = nil
    ) {
        self.mouseController = mouseController
        self.settings = settings
        self.hintController = hintController
        self.gridController = gridController
        self.vimController = vimController
        self.actionController = actionController
        self.scrollController = scrollController ?? ScrollModeController()
        self.onActionExecuted = onActionExecuted

        self.hintController.delegate = self
        self.gridController.delegate = self
        self.vimController?.delegate = self
        self.vimController?.activate()
        self.actionController.delegate = self
        self.scrollController.delegate = self
    }

    // MARK: - Internal

    var isRunning = false

    @discardableResult
    func start() -> Bool {
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                return Unmanaged<EventTapManager>.fromOpaque(refcon).takeUnretainedValue().handleEvent(
                    type: type,
                    event: event
                )
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let tap = eventTap else {
            logError(
                .eventTap,
                "CGEvent tap creation failed — check Accessibility + Input Monitoring in System Settings"
            )
            return false
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
        stopTimer()
    }

    // MARK: - Private

    /// States
    private enum AppMode {
        case inactive
        case command // Modifier held
        case hint // Hint Mode active (modifier irrelevant)
        case grid // Grid Mode active
        case action // Action Mode active (Spotlight-style overlay)
        case scroll // Scroll Mode active (target scroll area)
    }

    private var mode: AppMode = .inactive
    // Cached action vectors for pressed keys (avoids lookup in 60fps tick)
    private var movementVectors: [UInt16: CGVector] = [:]
    private var scrollVectors: [UInt16: CGVector] = [:]
    private var displayTimer: DispatchSourceTimer?

    // gg sequence state for scroll mode (scroll-to-top)
    private var pendingG = false
    private var pendingGTime: CFTimeInterval = 0

    // Injected dependencies
    private let mouseController: MouseControlling
    private let settings: SettingsProviding
    private let hintController: HintModeControlling
    private let gridController: GridModeControlling
    private var vimController: VIMModeControlling?
    private let actionController: ActionModeControlling
    private let scrollController: ScrollModeControlling

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let onActionExecuted: ((String, UInt16) -> Void)?

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let isKeyDown = type == .keyDown

        // VIM MODE HANDLING
        // Lazily create VIM controller when enabled
        if settings.vimModeEnabled && vimController == nil {
            vimController = VIMModeController(settings: settings)
            vimController?.delegate = self
            vimController?.activate()
        } else if !settings.vimModeEnabled && vimController != nil {
            vimController?.deactivate()
            vimController = nil
        }

        // Skip VIM handling when in Hint, Grid, or Action mode - let those handlers take over
        let isInSpecialMode = (mode == .hint || mode == .grid || mode == .action || mode == .scroll)

        // If VIM mode is enabled, route through VIM controller first
        if let vimController, settings.vimModeEnabled, !isInSpecialMode {
            // Check for secure text fields (password) -> force insert
            if vimController.isActive && vimController.checkSecureFieldFocus() {
                vimController.enterInsert()
            }

            // Only process keyDown/keyUp for VIM
            if type == .keyDown || type == .keyUp {
                let result = vimController.handleKeyEvent(keyCode: keyCode, flags: flags, isKeyDown: isKeyDown)

                switch result {
                case .consumed:
                    return nil

                case .passThrough:
                    // In VIM Insert mode, let event through normally
                    break

                case .enterHint:
                    enterHintMode(inDragMode: false)
                    return nil

                case .enterGrid:
                    enterGridMode(inDragMode: false)
                    return nil

                case .enterAction:
                    enterActionMode()
                    return nil

                case .enterHintDrag:
                    enterHintMode(inDragMode: true)
                    return nil

                case .enterGridDrag:
                    enterGridMode(inDragMode: true)
                    return nil

                case .enterScroll:
                    enterScrollMode()
                    return nil

                case let .movement(vector):
                    if isKeyDown {
                        movementVectors[keyCode] = vector
                        startTimerIfNeeded()
                    } else {
                        movementVectors.removeValue(forKey: keyCode)
                        if movementVectors.isEmpty && scrollVectors.isEmpty {
                            stopTimer()
                        }
                    }
                    return nil

                case let .scroll(vector):
                    if isKeyDown {
                        scrollVectors[keyCode] = vector
                        startTimerIfNeeded()
                    } else {
                        scrollVectors.removeValue(forKey: keyCode)
                        if movementVectors.isEmpty && scrollVectors.isEmpty {
                            stopTimer()
                            mouseController.stopScrolling()
                        }
                    }
                    return nil

                case let .action(action):
                    handleVIMAction(action)
                    return nil
                }
            }

            // VIM Insert mode - continue with normal event handling (passthrough)
            // This allows classic mode to work when VIM is in Insert mode
            if case .insert = vimController.state {
                // Fall through to classic mode handling
            } else {
                // VIM Normal/Pending mode - block all events except what VIM handles
                // This includes flagsChanged events (modifier keys)
                return nil
            }
        }

        // CLASSIC MODE HANDLING (VIM disabled OR VIM in Insert mode)
        let isModifierPressed = settings.activationModifiers.matches(flags)

        // 1. STATE MANAGEMENT
        // Hint Mode stays active until ESC or click
        if mode == .hint {
            if type == .keyDown {
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

                // Escape always exits
                if keyCode == 0x35 {
                    exitHintMode()
                    return nil
                }

                // 2. BACKSPACE (0x33) → delete character
                if keyCode == 0x33 {
                    if hintController.handleBackspace() {
                        return nil
                    }
                }

                // Use NSEvent to get the actual typed character
                if let nsEvent = NSEvent(cgEvent: event),
                   let chars = nsEvent.characters?.lowercased(),
                   let char = chars.first {
                    // Check if character is in allowed hint characters
                    if settings.hintCharacters.lowercased().contains(char) {
                        if hintController.handleChar(char) {
                            return nil
                        }
                    }
                }
            }
            return nil // In Hint Mode, block all other keys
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
                            if movementVectors.isEmpty {
                                stopTimer()
                            }
                        }
                        return nil
                    case .moveDown:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: 0, dy: 1)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty {
                                stopTimer()
                            }
                        }
                        return nil
                    case .moveLeft:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: -1, dy: 0)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty {
                                stopTimer()
                            }
                        }
                        return nil
                    case .moveRight:
                        if type == .keyDown {
                            movementVectors[keyCode] = CGVector(dx: 1, dy: 0)
                            startTimerIfNeeded()
                        } else if type == .keyUp {
                            movementVectors.removeValue(forKey: keyCode)
                            if movementVectors.isEmpty {
                                stopTimer()
                            }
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

        // Action Mode handling
        // We consume ALL events and manually forward characters to the controller
        // (passing through doesn't work - events go to focused app, not our overlay)
        if mode == .action {
            if type == .keyDown {
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                let hasCmd = flags.contains(.maskCommand)

                // Special keys handled by controller (Escape, Enter, arrows)
                if actionController.handleKeyCode(keyCode, flags: flags) {
                    return nil
                }

                // Cmd+A - select all (clear query for fresh start)
                if hasCmd && keyCode == 0x00 {
                    actionController.clearQuery()
                    return nil
                }

                // Cmd+V - paste from clipboard
                if hasCmd && keyCode == 0x09 {
                    if let clipboard = NSPasteboard.general.string(forType: .string) {
                        let firstLine = clipboard.components(separatedBy: .newlines).first ?? clipboard
                        actionController.appendToQuery(firstLine.trimmingCharacters(in: .whitespaces))
                    }
                    return nil
                }

                // Cmd+Backspace - clear entire query
                if hasCmd && keyCode == 0x33 {
                    actionController.clearQuery()
                    return nil
                }

                // Regular Backspace - remove last character
                if keyCode == 0x33 {
                    actionController.handleBackspace()
                    return nil
                }

                // Skip other Cmd combinations (don't type them)
                if hasCmd {
                    return nil
                }

                // Convert keycode to character and add to query
                if let nsEvent = NSEvent(cgEvent: event),
                   let chars = nsEvent.characters,
                   !chars.isEmpty {
                    actionController.appendToQuery(chars)
                }
            }
            return nil // Consume all events in action mode
        }

        // Scroll Mode handling
        if mode == .scroll {
            if type == .keyDown {
                // Escape exits scroll mode
                if keyCode == 0x35 {
                    pendingG = false
                    exitScrollMode()
                    return nil
                }

                // Space (0x31) / Enter (0x24) exit scroll mode
                if keyCode == 0x31 || keyCode == 0x24 {
                    pendingG = false
                    exitScrollMode()
                    return nil
                }

                // If target selected, handle VIM-like scroll keys
                if let targetPoint = scrollController.scrollTargetPoint {
                    let hasShift = flags.contains(.maskShift)

                    // NOTE: macOS natural scrolling — negative wheel = content scrolls up
                    // (viewport moves down = see later content). Signs are inverted vs intuition.

                    // G (shift+g = 0x05) → scroll to bottom
                    if keyCode == 0x05 && hasShift {
                        pendingG = false
                        mouseController.scrollBurstAt(dy: -50_000, location: targetPoint)
                        return nil
                    }

                    // g (0x05 without shift) → gg sequence
                    if keyCode == 0x05 && !hasShift {
                        let now = CACurrentMediaTime()
                        if pendingG && (now - pendingGTime) < 0.5 {
                            // Second g within timeout → scroll to top
                            pendingG = false
                            mouseController.scrollBurstAt(dy: 50_000, location: targetPoint)
                        } else {
                            pendingG = true
                            pendingGTime = now
                        }
                        return nil
                    }

                    // Any other key resets gg pending
                    if pendingG {
                        pendingG = false
                    }

                    // j (0x26) → scroll down (continuous)
                    if keyCode == 0x26 {
                        scrollVectors[keyCode] = CGVector(dx: 0, dy: -1)
                        startTimerIfNeeded()
                        return nil
                    }
                    // k (0x28) → scroll up (continuous)
                    if keyCode == 0x28 {
                        scrollVectors[keyCode] = CGVector(dx: 0, dy: 1)
                        startTimerIfNeeded()
                        return nil
                    }
                    // h (0x04) → scroll left (continuous)
                    if keyCode == 0x04 {
                        scrollVectors[keyCode] = CGVector(dx: 1, dy: 0)
                        startTimerIfNeeded()
                        return nil
                    }
                    // l (0x25) → scroll right (continuous)
                    if keyCode == 0x25 {
                        scrollVectors[keyCode] = CGVector(dx: -1, dy: 0)
                        startTimerIfNeeded()
                        return nil
                    }
                    // d (0x02) → half-page down burst
                    if keyCode == 0x02 {
                        mouseController.scrollBurstAt(dy: -500, location: targetPoint)
                        return nil
                    }
                    // u (0x20) → half-page up burst
                    if keyCode == 0x20 {
                        mouseController.scrollBurstAt(dy: 500, location: targetPoint)
                        return nil
                    }

                    // Also support configured scroll keys
                    if let action = settings.action(for: keyCode) {
                        switch action {
                        case .scrollUp:
                            scrollVectors[keyCode] = CGVector(dx: 0, dy: -1)
                            startTimerIfNeeded()
                            return nil
                        case .scrollDown:
                            scrollVectors[keyCode] = CGVector(dx: 0, dy: 1)
                            startTimerIfNeeded()
                            return nil
                        case .scrollLeft:
                            scrollVectors[keyCode] = CGVector(dx: -1, dy: 0)
                            startTimerIfNeeded()
                            return nil
                        case .scrollRight:
                            scrollVectors[keyCode] = CGVector(dx: 1, dy: 0)
                            startTimerIfNeeded()
                            return nil
                        default:
                            break
                        }
                    }
                }

                // Backspace during hint selection
                if keyCode == 0x33 {
                    if scrollController.handleBackspace() {
                        return nil
                    }
                }

                // Hint characters during selection phase
                if let nsEvent = NSEvent(cgEvent: event),
                   let chars = nsEvent.characters?.lowercased(),
                   let char = chars.first {
                    if settings.hintCharacters.lowercased().contains(char) {
                        if scrollController.handleChar(char) {
                            return nil
                        }
                    }
                }
            } else if type == .keyUp {
                // Stop scroll vectors on key up
                if scrollVectors[keyCode] != nil {
                    scrollVectors.removeValue(forKey: keyCode)
                    if scrollVectors.isEmpty {
                        stopTimer()
                        mouseController.stopScrolling()
                    }
                    return nil
                }
            }
            return nil // Block all other keys in scroll mode
        }

        // Check activation modifier for Command Mode
        _ = (mode == .command)
        if isModifierPressed {
            mode = .command
        } else {
            mode = .inactive
        }

        // If Command Mode exits while movement/scroll is active,
        // keep timer running until all keys are released.
        // Only clear when no active vectors remain.

        // 2. COMMAND HANDLING
        if mode == .command {
            // Only KeyDown/KeyUp events are relevant here
            if type != .keyDown, type != .keyUp {
                return Unmanaged.passUnretained(event)
            }

            // Check mapping
            if let action = settings.action(for: keyCode) {
                if type == .keyDown {
                    handleKeyDown(action: action, keyCode: keyCode)
                } else {
                    handleKeyUp(action: action, keyCode: keyCode)
                }
                return nil // Consume event
            }
        }

        // 3. Handle active keys even in inactive mode
        // Keys that started an action in command mode should continue until released
        // We must block BOTH keyDown (repeats) AND keyUp for these keys
        if mode == .inactive {
            // Check if THIS specific key is currently active (has a vector)
            let isActiveKey = movementVectors[keyCode] != nil || scrollVectors[keyCode] != nil

            if isActiveKey {
                if type == .keyUp {
                    // Key released - remove from active vectors
                    if let action = settings.action(for: keyCode) {
                        handleKeyUp(action: action, keyCode: keyCode)
                    }
                }
                // Block both keyDown (repeats) and keyUp for active keys
                return nil
            }
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleKeyDown(action: MouseAction, keyCode: UInt16) {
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
            scrollVectors[keyCode] = CGVector(dx: 0, dy: -1)
            startTimerIfNeeded()
        case .scrollDown:
            scrollVectors[keyCode] = CGVector(dx: 0, dy: 1)
            startTimerIfNeeded()
        case .scrollLeft:
            scrollVectors[keyCode] = CGVector(dx: -1, dy: 0)
            startTimerIfNeeded()
        case .scrollRight:
            scrollVectors[keyCode] = CGVector(dx: 1, dy: 0)
            startTimerIfNeeded()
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
        }
    }

    private func handleKeyUp(action _: MouseAction, keyCode: UInt16) {
        movementVectors.removeValue(forKey: keyCode)
        scrollVectors.removeValue(forKey: keyCode)

        if movementVectors.isEmpty, scrollVectors.isEmpty {
            stopTimer()
            mouseController.stopScrolling()
        }
    }

    // MARK: - Lo

    private func startTimerIfNeeded() {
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

    private func stopTimer() {
        displayTimer?.cancel()
        displayTimer = nil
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

    private func handleVIMAction(_ action: VIMAction) {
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

    private func enterHintMode(inDragMode: Bool = false) {
        mode = .hint
        movementVectors.removeAll() // Stop movement
        stopTimer()

        // In drag mode, perform mouseDown at current cursor position first
        if inDragMode {
            mouseController.toggleDrag(modifiers: settings.dragModeModifierFlags)
        }

        hintController.activate(inDragMode: inDragMode)
    }

    private func exitHintMode() {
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

    private func enterGridMode(inDragMode: Bool = false) {
        mode = .grid
        movementVectors.removeAll()
        stopTimer()

        // In drag mode, perform mouseDown at current cursor position first
        if inDragMode {
            mouseController.toggleDrag(modifiers: settings.dragModeModifierFlags)
        }

        gridController.activate(inDragMode: inDragMode)
    }

    private func exitGridMode() {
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

    private func enterActionMode() {
        mode = .action
        movementVectors.removeAll()
        stopTimer()
        actionController.activate()
    }

    private func exitActionMode() {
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

    private func enterScrollMode() {
        mode = .scroll
        movementVectors.removeAll()
        scrollVectors.removeAll()
        stopTimer()
        mouseController.stopScrolling()
        scrollController.activate()
    }

    private func exitScrollMode() {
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

// MARK: HintModeDelegate

/// Delegate conformance for EventTapManager
extension EventTapManager: HintModeDelegate {
    func hintModeDidMoveCursor(to point: CGPoint) {
        mouseController.moveTo(point)
    }

    func hintModeDidSelectElement(at point: CGPoint) {
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.hintMode[0x31] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitHintMode()
            }
            return
        }

        // Legacy fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.mouseController.click(modifiers: [])
            self.exitHintMode()
        }
    }

    func hintModeDidCancel() {
        exitHintMode()
    }

    // MARK: - Hint Mode Drag Operations

    func hintModeDidStartDrag() {
        logInfo(.hintMode, "Starting drag")
        mouseController.toggleDrag(modifiers: [])
    }

    func hintModeDidCompleteDrag(at point: CGPoint) {
        logInfo(.hintMode, "Completing drag at \(point)")
        mouseController.moveTo(point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            mouseController.toggleDrag(modifiers: []) // Release drag
            exitHintMode()
        }
    }

    func hintModeDidCancelDrag() {
        logInfo(.hintMode, "Cancelling drag")
        mouseController.toggleDrag(modifiers: []) // Release drag
    }
}

// MARK: GridModeDelegate

/// Grid Mode Delegate Conformance
extension EventTapManager: GridModeDelegate {
    func gridModeDidMoveCursor(to point: CGPoint) {
        mouseController.moveTo(point)
    }

    func gridModeDidSelectPosition(_ point: CGPoint, action: GridClickAction) {
        mouseController.moveTo(point)

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitGridMode()
            }
            return
        }

        // Legacy fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            switch action {
            case .leftClick:
                mouseController.click(modifiers: [])
            case .rightClick:
                mouseController.rightClick(modifiers: [])
            }
            exitGridMode()
        }
    }

    func gridModeDidClick(action: GridClickAction) {
        logDebug(.gridMode, "didClick: \(action)")

        // Try config first (Space = 0x31)
        if let clickConfig = settings.modeClickConfig.gridMode[0x31] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                mouseController.performClick(
                    button: clickConfig.mouseButton,
                    clickType: clickConfig.clickType,
                    modifiers: clickConfig.modifierFlags
                )
                exitGridMode()
            }
            return
        }

        // Legacy fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            switch action {
            case .leftClick:
                logDebug(.mouse, "Click: left")
                mouseController.click(modifiers: [])
            case .rightClick:
                logDebug(.mouse, "Click: right")
                mouseController.rightClick(modifiers: [])
            }
            exitGridMode()
        }
    }

    func gridModeDidCancel() {
        exitGridMode()
    }

    // MARK: - Grid Mode Drag Operations

    func gridModeDidStartDrag() {
        logInfo(.gridMode, "Starting drag")
        mouseController.toggleDrag(modifiers: [])
    }

    func gridModeDidCompleteDrag(at point: CGPoint) {
        logInfo(.gridMode, "Completing drag at \(point)")
        mouseController.moveTo(point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            mouseController.toggleDrag(modifiers: []) // Release drag
            exitGridMode()
        }
    }

    func gridModeDidCancelDrag() {
        logInfo(.gridMode, "Cancelling drag")
        mouseController.toggleDrag(modifiers: []) // Release drag
    }
}

// MARK: VIMModeDelegate

extension EventTapManager: VIMModeDelegate {
    func vimModeDidChangeState(_ newState: VIMState) {
        // Notify UI about state change (for indicator update)
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .vimModeStateChanged,
                object: nil,
                userInfo: ["state": newState]
            )
        }
    }

    func vimModeDidRequestHintMode() {
        enterHintMode()
    }

    func vimModeDidRequestGridMode() {
        enterGridMode()
    }

    func vimModeDidRequestMovement(_: CGVector) {
        // Movement handled via return value in handleKeyEvent
    }

    func vimModeDidRequestAction(_ action: VIMAction) {
        handleVIMAction(action)
    }

    func vimModeDidUpdateLeaderSequence(_ keys: [UInt16]) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .vimLeaderSequenceUpdated,
                object: nil,
                userInfo: ["keys": keys]
            )
        }
    }
}

// MARK: ActionModeDelegate

extension EventTapManager: ActionModeDelegate {
    func actionModeDidExecute(action _: ActionItem) {
        exitActionMode()
    }

    func actionModeDidCancel() {
        exitActionMode()
    }
}

// MARK: ScrollModeDelegate

extension EventTapManager: ScrollModeDelegate {
    func scrollModeDidActivate() {
        // Hints are showing — mode stays .scroll
    }

    func scrollModeDidSelectTarget() {
        // Target selected — scroll keys now active via tick()
    }

    func scrollModeDidCancel() {
        exitScrollMode()
    }
}
