import Carbon.HIToolbox
import Cocoa
import CoreGraphics

// MARK: - EventTapInvalidationRelay

/// Keeps the C invalidation callback Sendable and moves AppKit/controller teardown onto MainActor.
nonisolated final class EventTapInvalidationRelay: @unchecked Sendable {
    @MainActor weak var manager: EventTapManager?

    func receiveInvalidation() {
        Task { @MainActor [weak self] in
            self?.manager?.eventTapDidInvalidate()
        }
    }
}

// MARK: - EventTapManager

class EventTapManager {
    // MARK: - Lifecycle

    deinit {
        _ = MainActor.assumeIsolated {
            quiesce(reason: InteractionSession.CleanupReason.ownerDeinitialized)
        }
    }

    /// Production initializer with default dependencies
    convenience init(
        onActionExecuted: ((String, UInt16) -> Void)? = nil,
        onUnexpectedStop: (() -> Void)? = nil
    ) {
        let settings = UserSettings.shared

        self.init(
            mouseController: MouseController.shared,
            settings: settings,
            hintController: HintModeController(),
            gridController: GridModeController(),
            makeVIMController: { VIMModeController(settings: settings) },
            actionController: ActionModeController(),
            onActionExecuted: onActionExecuted,
            onUnexpectedStop: onUnexpectedStop
        )
    }

    /// Full DI initializer for testing
    init(
        mouseController: MouseControlling,
        settings: SettingsProviding,
        hintController: HintModeControlling,
        gridController: GridModeControlling,
        vimController: VIMModeControlling? = nil,
        makeVIMController: (@MainActor () -> any VIMModeControlling)? = nil,
        actionController: ActionModeControlling,
        scrollController: ScrollModeControlling? = nil,
        dragEventPoster: (any DragEventPosting)? = nil,
        frameDriver: (any FrameDriving)? = nil,
        clickPolicy: ClickPolicy = .standard,
        displayGeometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current },
        clock: @escaping () -> CFTimeInterval = CACurrentMediaTime,
        isSecureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() },
        onActionExecuted: ((String, UInt16) -> Void)? = nil,
        onUnexpectedStop: (() -> Void)? = nil
    ) {
        self.mouseController = mouseController
        self.settings = settings
        self.hintController = hintController
        self.gridController = gridController
        self.vimController = vimController
        self.makeVIMController = makeVIMController
        self.actionController = actionController
        self.scrollController = scrollController ?? ScrollModeController()
        interactionSession = InteractionSession(eventPoster: dragEventPoster ?? SystemDragEventPoster())
        self.frameDriver = frameDriver ?? DisplayLinkFrameDriver()
        self.clickPolicy = clickPolicy
        self.displayGeometry = displayGeometry
        self.clock = clock
        self.isSecureInputEnabled = isSecureInputEnabled
        self.onActionExecuted = onActionExecuted
        self.onUnexpectedStop = onUnexpectedStop
        invalidationRelay = EventTapInvalidationRelay()

        self.hintController.delegate = self
        self.gridController.delegate = self
        self.vimController?.delegate = self
        self.actionController.delegate = self
        self.scrollController.delegate = self
        invalidationRelay.manager = self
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
    /// Unit vectors of held motion keys; the frame clock sums them (no settings lookup per frame).
    var movementVectors: [UInt16: CGVector] = [:]
    var scrollVectors: [UInt16: CGVector] = [:]
    /// Display-synchronized clock; runs only while a motion key is held.
    let frameDriver: any FrameDriving
    let clickPolicy: ClickPolicy
    let displayGeometry: () -> DisplayGeometry
    /// Per-hold motion state; rebuilt from a settings snapshot when the clock starts.
    var pointerMotion = PointerMotionModel(profile: PointerMotionProfile(cruiseSpeed: 1250, accelerates: true))
    var scrollMotion = ScrollMotionModel(profile: ScrollMotionProfile(speed: 625, accelerates: true, maxFactor: 3))
    var lastFrameTimestamp: CFTimeInterval?
    /// ⇧ currently held (precision speed).
    var isPrecisionHeld = false

    /// Key-downs the command layer consumed; their key-ups (and auto-repeats) are consumed too, whatever happened
    /// to the modifiers or the mode in between.
    var consumedKeyDowns = KeyCodeSet()
    var activationGesture = ActivationGestureDetector()
    /// Injected for tap-vs-hold tests; `CACurrentMediaTime` in production (CGEvent timestamps are 0 for
    /// synthesized events and not reliably nanoseconds).
    let clock: () -> CFTimeInterval
    /// Carbon `IsSecureEventInputEnabled`: password fields hide key-downs from the tap, so a "tap" is untrustworthy.
    let isSecureInputEnabled: () -> Bool

    // gg sequence state for scroll mode (scroll-to-top)
    var pendingG = false
    var pendingGTime: CFTimeInterval = 0

    // Injected dependencies
    let mouseController: MouseControlling
    let settings: SettingsProviding
    let hintController: HintModeControlling
    let gridController: GridModeControlling
    var vimController: VIMModeControlling?
    let makeVIMController: (@MainActor () -> any VIMModeControlling)?
    var isVIMControllerActive = false
    var drainingVIMControllers: [any VIMModeControlling] = []
    let actionController: ActionModeControlling
    let scrollController: ScrollModeControlling
    let interactionSession: InteractionSession
    let invalidationRelay: EventTapInvalidationRelay

    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var displayObserver: NSObjectProtocol?

    let onActionExecuted: ((String, UInt16) -> Void)?
    let onUnexpectedStop: (() -> Void)?
    var pendingEffectTask: Task<Void, Never>?
    var drainingEffectTasks: [Task<Void, Never>] = []

    @discardableResult
    func start() -> Bool {
        guard !isRunning else {
            return true
        }
        synchronizeVIMController(allowActivation: false)
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) | (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let relay = Unmanaged<EventTapInvalidationRelay>.fromOpaque(refcon).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    guard let manager = relay.manager else {
                        return Unmanaged.passUnretained(event)
                    }
                    return manager.handleEvent(type: type, event: event)
                }
            },
            userInfo: Unmanaged.passUnretained(invalidationRelay).toOpaque()
        )

        guard let tap = eventTap else {
            logError(
                .eventTap,
                "CGEvent tap creation failed — check Accessibility + Input Monitoring in System Settings"
            )
            quiesce(reason: InteractionSession.CleanupReason.eventTapFailure)
            return false
        }
        CFMachPortSetInvalidationCallBack(tap) { _, info in
            guard let info else {
                return
            }
            Unmanaged<EventTapInvalidationRelay>.fromOpaque(info).takeUnretainedValue().receiveInvalidation()
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        synchronizeVIMController()
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        observeDisplayChanges()
        hintController.startPreparation()
        return true
    }

    func stop(reason: InteractionSession.CleanupReason = .appDisabled) {
        quiesce(reason: reason)
    }

    @discardableResult
    func quiesce(reason: InteractionSession.CleanupReason) -> MouselessInputQuiesceResult {
        if let tap = eventTap {
            CFMachPortSetInvalidationCallBack(tap, nil)
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        stopObservingDisplayChanges()
        isRunning = false
        pendingEffectTask?.cancel()
        if let pendingEffectTask {
            drainingEffectTasks.append(pendingEffectTask)
            self.pendingEffectTask = nil
        }
        hintController.stopPreparation()
        hintController.deactivate()
        gridController.deactivate()
        actionController.shutdown()
        scrollController.shutdown()
        vimController?.deactivate()
        isVIMControllerActive = false
        mode = .inactive
        movementVectors.removeAll()
        scrollVectors.removeAll()
        consumedKeyDowns.removeAll()
        activationGesture.reset()
        pendingG = false
        stopMotion()
        mouseController.invalidatePositionCache()
        switch interactionSession.cleanup(reason: reason) {
        case .inactive,
             .released:
            return .quiesced
        case .releaseFailed:
            return .interactionReleaseFailed
        }
    }

    func drain() async {
        let effects = drainingEffectTasks
        drainingEffectTasks = []
        for task in effects {
            await task.value
        }
        await hintController.drain()
        await gridController.drain()
        await actionController.drain()
        await scrollController.drain()
        await vimController?.drain()
        let retiredVIMControllers = drainingVIMControllers
        drainingVIMControllers = []
        for controller in retiredVIMControllers {
            await controller.drain()
        }
    }

    func eventTapDidInvalidate() {
        _ = quiesce(reason: InteractionSession.CleanupReason.eventTapFailure)
        onUnexpectedStop?()
    }
}

// MARK: MouselessInputControlling

extension EventTapManager: MouselessInputControlling {
    func quiesce(reason: MouselessRuntimeStopReason) -> MouselessInputQuiesceResult {
        quiesce(reason: reason.interactionCleanupReason)
    }

    func cancelActiveInteractionForSleep() {
        hintController.invalidatePreparation()
        cancelActiveInteraction(reason: .systemSleep)
    }

    func settingsDidChange() async {
        hintController.invalidatePreparation()
        synchronizeVIMController()
        let retiredVIMControllers = drainingVIMControllers
        drainingVIMControllers = []
        for controller in retiredVIMControllers {
            await controller.drain()
        }
    }
}

extension MouselessRuntimeStopReason {
    fileprivate var interactionCleanupReason: InteractionSession.CleanupReason {
        switch self {
        case .appDisabled:
            .appDisabled
        case .accessibilityPermissionRevoked:
            .accessibilityPermissionRevoked
        case .eventTapFailure:
            .eventTapFailure
        case .appTermination:
            .appTermination
        case .ownerDeinitialized:
            .ownerDeinitialized
        }
    }
}
