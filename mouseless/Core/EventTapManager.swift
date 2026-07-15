import Cocoa
import CoreGraphics

// MARK: - EventTapManager

class EventTapManager {
    // MARK: - Lifecycle

    deinit {
        _ = MainActor.assumeIsolated {
            interactionSession.cleanup(reason: .ownerDeinitialized)
        }
    }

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
        dragEventPoster: (any DragEventPosting)? = nil,
        onActionExecuted: ((String, UInt16) -> Void)? = nil
    ) {
        self.mouseController = mouseController
        self.settings = settings
        self.hintController = hintController
        self.gridController = gridController
        self.vimController = vimController
        self.actionController = actionController
        self.scrollController = scrollController ?? ScrollModeController()
        interactionSession = InteractionSession(eventPoster: dragEventPoster ?? SystemDragEventPoster())
        self.onActionExecuted = onActionExecuted

        self.hintController.delegate = self
        self.gridController.delegate = self
        self.vimController?.delegate = self
        self.vimController?.activate()
        self.actionController.delegate = self
        self.scrollController.delegate = self
    }

    // MARK: - Internal

    /// States
    enum AppMode {
        case inactive
        case command // Modifier held
        case hint // Hint Mode active (modifier irrelevant)
        case grid // Grid Mode active
        case action // Action Mode active (Spotlight-style overlay)
        case scroll // Scroll Mode active (target scroll area)
    }

    enum EventRoutingDecision: Equatable {
        case continueRouting
        case consume
        case passThrough

        // MARK: - Internal

        func output(for event: CGEvent) -> Unmanaged<CGEvent>? {
            switch self {
            case .continueRouting:
                Unmanaged.passUnretained(event)
            case .consume:
                nil
            case .passThrough:
                Unmanaged.passUnretained(event)
            }
        }
    }

    var isRunning = false

    var mode: AppMode = .inactive
    // Cached action vectors for pressed keys (avoids lookup in 60fps tick)
    var movementVectors: [UInt16: CGVector] = [:]
    var scrollVectors: [UInt16: CGVector] = [:]
    var displayTimer: DispatchSourceTimer?

    // gg sequence state for scroll mode (scroll-to-top)
    var pendingG = false
    var pendingGTime: CFTimeInterval = 0

    // Injected dependencies
    let mouseController: MouseControlling
    let settings: SettingsProviding
    let hintController: HintModeControlling
    let gridController: GridModeControlling
    var vimController: VIMModeControlling?
    let actionController: ActionModeControlling
    let scrollController: ScrollModeControlling
    let interactionSession: InteractionSession

    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?

    let onActionExecuted: ((String, UInt16) -> Void)?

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
            cancelActiveInteraction(reason: .eventTapFailure)
            return false
        }
        CFMachPortSetInvalidationCallBack(tap) { _, info in
            guard let info else {
                return
            }
            Unmanaged<EventTapManager>.fromOpaque(info).takeUnretainedValue().eventTapDidInvalidate()
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        return true
    }

    func stop(reason: InteractionSession.CleanupReason = .appDisabled) {
        cancelActiveInteraction(reason: reason)
        if let tap = eventTap {
            CFMachPortSetInvalidationCallBack(tap, nil)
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

    func eventTapDidInvalidate() {
        cancelActiveInteraction(reason: .eventTapFailure)
        eventTap = nil
        runLoopSource = nil
        isRunning = false
    }
}
