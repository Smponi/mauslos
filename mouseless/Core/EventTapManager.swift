import Carbon.HIToolbox
import Cocoa
import CoreGraphics

// MARK: - EventTapMainRelay

/// The router's way back to the MainActor: effect drains and Mach-port invalidation are hopped onto main here.
/// `@unchecked Sendable` because of the MainActor-isolated weak `manager` (only touched on main) and the scheduler
/// (itself Sendable).
nonisolated final class EventTapMainRelay: @unchecked Sendable {
    // MARK: - Lifecycle

    init(scheduler: any InputEffectScheduling) {
        self.scheduler = scheduler
    }

    // MARK: - Internal

    @MainActor weak var manager: EventTapManager?

    func receiveInvalidation() {
        Task { @MainActor [weak self] in
            self?.manager?.eventTapDidInvalidate()
        }
    }

    /// Called by the effect queue on the producing thread; one main hop drains everything queued by then.
    func effectsReady() {
        scheduler.schedule { [weak self] in
            MainActor.assumeIsolated {
                self?.manager?.drainInputEffects()
            }
        }
    }

    // MARK: - Private

    private let scheduler: any InputEffectScheduling
}

// MARK: - InputEffectScheduling

/// How effect drains reach the main thread. Production: `DispatchQueue.main.async`; race tests: a manual queue.
nonisolated protocol InputEffectScheduling: Sendable {
    /// `work` must run on the main thread.
    func schedule(_ work: @escaping @Sendable () -> Void)
}

// MARK: - MainQueueEffectScheduler

nonisolated struct MainQueueEffectScheduler: InputEffectScheduling {
    func schedule(_ work: @escaping @Sendable () -> Void) {
        DispatchQueue.main.async(execute: work)
    }
}

// MARK: - EventTapManager

/// Main-side owner of the input pipeline: tap lifecycle, mode controllers, motion and drags. The consume/pass
/// decision itself lives in `InputRoutingCore` (ADR 0011); this class applies its effects and tells it when a
/// mode ends on main.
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
        clock: @escaping @Sendable () -> CFTimeInterval = CACurrentMediaTime,
        isSecureInputEnabled: @escaping @Sendable () -> Bool = { IsSecureEventInputEnabled() },
        effectScheduler: any InputEffectScheduling = MainQueueEffectScheduler(),
        settingsStore: UserDefaults = .mouseless,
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
        self.settingsStore = settingsStore
        self.onActionExecuted = onActionExecuted
        self.onUnexpectedStop = onUnexpectedStop
        let relay = EventTapMainRelay(scheduler: effectScheduler)
        mainRelay = relay
        router = InputRoutingCore(
            effects: InputEffectQueue { relay.effectsReady() },
            preparationActivity: hintController.preparationActivity ?? PreparationActivity(),
            clock: clock,
            isSecureInputEnabled: isSecureInputEnabled
        )
        effectBatch.reserveCapacity(16)

        self.hintController.delegate = self
        self.gridController.delegate = self
        self.vimController?.delegate = self
        self.actionController.delegate = self
        self.scrollController.delegate = self
        relay.manager = self
    }

    // MARK: - Internal

    typealias AppMode = InputMode

    /// The router owns the consume/pass decision; main follows it through effects.
    let router: InputRoutingCore
    let mainRelay: EventTapMainRelay

    /// Main's mode: what the controllers and overlays currently show. Follows the router (effects) and is adopted
    /// by it when main ends a mode on its own (`reconcileRouterMode`).
    var mode: AppMode = .inactive
    /// Router generation of the mode main is in; mode-bound effects from older generations are dropped.
    var appliedGeneration: UInt64 = 0
    /// The router's mode as main last learned it.
    var routerMode: InputMode = .inactive
    var modeTransactionDepth = 0
    var isDrainingEffects = false
    var effectBatch: [StampedEffect] = []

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
    /// ⇧ currently held (precision speed); set by the router's `.precisionChanged`.
    var isPrecisionHeld = false

    // gg sequence state for scroll mode (scroll-to-top)
    var pendingG = false
    var pendingGTime: CFTimeInterval = 0

    // Injected dependencies
    let mouseController: MouseControlling
    let settings: SettingsProviding
    let settingsStore: UserDefaults
    let hintController: HintModeControlling
    let gridController: GridModeControlling
    var vimController: VIMModeControlling?
    let makeVIMController: (@MainActor () -> any VIMModeControlling)?
    var isVIMControllerActive = false
    var drainingVIMControllers: [any VIMModeControlling] = []
    let actionController: ActionModeControlling
    let scrollController: ScrollModeControlling
    let interactionSession: InteractionSession

    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var displayObserver: NSObjectProtocol?
    var settingsObserver: NSObjectProtocol?
    var isSnapshotRefreshScheduled = false

    let onActionExecuted: ((String, UInt16) -> Void)?
    let onUnexpectedStop: (() -> Void)?
    var pendingEffectTask: Task<Void, Never>?
    var drainingEffectTasks: [Task<Void, Never>] = []

    /// Mirrors into the router: a running router routes, a stopped one passes everything.
    var isRunning = false {
        didSet {
            guard isRunning != oldValue else {
                return
            }
            if isRunning {
                refreshRoutingSnapshot()
                appliedGeneration = router.start()
                routerMode = .inactive
            } else {
                router.stop()
            }
        }
    }

    /// Router state, for diagnostics and tests.
    var consumedKeyDowns: KeyCodeSet {
        get { router.read(\.consumedKeyDowns) }
        set { router.modify { $0.consumedKeyDowns = newValue } }
    }

    var activationGesture: ActivationGestureDetector {
        router.read(\.gesture)
    }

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
                let relay = Unmanaged<EventTapMainRelay>.fromOpaque(refcon).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    guard let manager = relay.manager else {
                        return Unmanaged.passUnretained(event)
                    }
                    return manager.handleEvent(type: type, event: event)
                }
            },
            userInfo: Unmanaged.passUnretained(mainRelay).toOpaque()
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
            Unmanaged<EventTapMainRelay>.fromOpaque(info).takeUnretainedValue().receiveInvalidation()
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        synchronizeVIMController()
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        observeSettingsChanges()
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
        stopObservingSettingsChanges()
        isRunning = false
        router.stop()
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
        routerMode = .inactive
        movementVectors.removeAll()
        scrollVectors.removeAll()
        isPrecisionHeld = false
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
        refreshRoutingSnapshot()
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
