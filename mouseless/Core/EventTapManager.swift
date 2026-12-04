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
            dragFeedback: DragFeedbackPresenter(),
            clickEchoFeedback: ClickEchoFeedback(),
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
        gestureFrameDriver: (any FrameDriving)? = nil,
        dragGesturePolicy: DragGesturePolicy = .standard,
        dragFeedback: (any DragFeedbackPresenting)? = nil,
        clickEchoFeedback: (any ClickEchoPresenting)? = nil,
        clickEchoInterval: @escaping () -> CFTimeInterval = { NSEvent.doubleClickInterval },
        clickPolicy: ClickPolicy = .standard,
        displayGeometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current },
        clock: @escaping @Sendable () -> CFTimeInterval = CACurrentMediaTime,
        isSecureInputEnabled: @escaping @Sendable () -> Bool = { IsSecureEventInputEnabled() },
        effectScheduler: any InputEffectScheduling = MainQueueEffectScheduler(),
        tapFactory: any EventTapFactory = SystemEventTapFactory(),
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
        self.gestureFrameDriver = gestureFrameDriver ?? DisplayLinkFrameDriver()
        self.dragGesturePolicy = dragGesturePolicy
        self.dragFeedback = dragFeedback
        self.clickEchoFeedback = clickEchoFeedback
        self.clickEchoInterval = clickEchoInterval
        self.clickPolicy = clickPolicy
        self.displayGeometry = displayGeometry
        self.settingsStore = settingsStore
        self.tapFactory = tapFactory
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
    /// Diagnostics: router → main latency (ns) of each applied batch. Nil in production.
    var onEffectsApplied: ((UInt64) -> Void)?

    /// Unit vectors of held motion keys; the frame clock sums them (no settings lookup per frame).
    var movementVectors: [UInt16: CGVector] = [:]
    var scrollVectors: [UInt16: CGVector] = [:]
    /// Display-synchronized clock; runs only while a motion key is held.
    let frameDriver: any FrameDriving
    let clickPolicy: ClickPolicy
    /// Own display clock for pick-drag gestures: independent of key-held motion, runs only while a gesture plays.
    let gestureFrameDriver: any FrameDriving
    let dragGesturePolicy: DragGesturePolicy
    /// Drag guidance (HUD + source ring); nil in tests and the inert host.
    let dragFeedback: (any DragFeedbackPresenting)?
    /// Hint/Grid (Drag) picking source or target.
    var dragPick: DragPick?
    /// The pick-drag gesture being played.
    var dragGesture: DragGesturePlayer?
    /// Grid's commit ring and click echo; nil in tests and the inert host.
    let clickEchoFeedback: (any ClickEchoPresenting)?
    /// The system double-click interval (`NSEvent.doubleClickInterval`), injected for tests.
    let clickEchoInterval: () -> CFTimeInterval
    /// The click Space posts while the router's click echo is armed.
    var pendingClickEcho: PendingClickEcho?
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

    let tapFactory: any EventTapFactory
    var tapHost: EventTapHost?
    /// Stopped hosts whose tap thread may still be winding down; joined by `drain()`.
    var retiredTapHosts: [EventTapHost] = []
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

    /// Installs the tap pair, enables it last, then reports running (Invariant 7).
    @discardableResult
    func start() -> Bool {
        guard !isRunning else {
            return true
        }
        synchronizeVIMController(allowActivation: false)
        refreshRoutingSnapshot()
        guard installTapHost(hosting: preferredHosting) else {
            logError(
                .eventTap,
                "CGEvent tap creation failed — check Accessibility + Input Monitoring in System Settings"
            )
            quiesce(reason: InteractionSession.CleanupReason.eventTapFailure)
            return false
        }
        synchronizeVIMController()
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
        removeTapHost()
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
        resetDragInteraction()
        endClickEcho()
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
        let hosts = retiredTapHosts
        retiredTapHosts = []
        for host in hosts {
            await host.waitUntilStopped()
        }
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
        rehostTapIfNeeded()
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
