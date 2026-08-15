import Cocoa

// MARK: - ScrollModeControlling

protocol ScrollModeControlling: AnyObject {
    var delegate: ScrollModeDelegate? { get set }
    var isActive: Bool { get }
    /// Non-nil when a scroll target has been selected; events should target this point.
    var scrollTargetPoint: CGPoint? { get }

    func activate()
    func deactivate()
    func shutdown()
    func drain() async

    /// Feed a hint character. Returns true if consumed.
    func handleChar(_ char: Character) -> Bool

    /// Handle backspace in hint selection. Returns true if consumed.
    func handleBackspace() -> Bool
}

extension ScrollModeControlling {
    func shutdown() {
        deactivate()
    }

    func drain() async {}
}

// MARK: - ScrollModeDelegate

protocol ScrollModeDelegate: AnyObject {
    /// Hints displayed — mode is in selecting state.
    func scrollModeDidActivate()
    /// A scroll target was selected — mode is now scrolling.
    func scrollModeDidSelectTarget()
    /// Mode cancelled or exited.
    func scrollModeDidCancel()
}

// MARK: - ScrollModeController

final class ScrollModeController: ScrollModeControlling {
    // MARK: - Lifecycle

    init(
        settings: SettingsProviding = UserSettings.shared,
        access: (any AccessibilityAccessing)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil
    ) {
        self.settings = settings
        self.access = access ?? AccessibilityRuntime.shared.access
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
    }

    deinit {
        teardownObservers()
    }

    // MARK: - Internal

    weak var delegate: ScrollModeDelegate?

    private(set) var isActive = false

    var scrollTargetPoint: CGPoint? {
        switch state {
        case let .scrolling(point, _, _):
            point
        default:
            nil
        }
    }

    func activate() {
        logInfo(.scrollMode, "Activating scroll mode")

        deactivateUI(animated: settings.animationsEnabled)
        teardownObservers()

        isActive = true
        state = .selecting

        setupAppSwitchObserver()

        guard let application = workspace.frontmostApplication() else {
            deactivate()
            delegate?.scrollModeDidCancel()
            return
        }
        let makeRequest: LatestScanCoordinator.MakeRequest = { generation in
            ScanRequestFactory.make(
                application: application,
                scope: .scrollAreas,
                settings: self.settings,
                generation: generation
            )
        }
        scanCoordinator.start(
            pid: application.pid,
            makeRequest: makeRequest,
            scan: access.scan
        ) { [weak self] snapshot in
            guard let self, isActive, case .selecting = state else {
                return
            }
            handleScanResults(snapshot.targets.compactMap(HintableElement.init(target:)))
        }
    }

    func deactivate() {
        logInfo(.scrollMode, "Deactivating scroll mode")
        scanCoordinator.cancel()
        cancelModeTasks()
        deactivateUI(animated: settings.animationsEnabled)
        teardownObservers()
        isActive = false
        state = .idle
    }

    func shutdown() {
        scanCoordinator.cancel()
        cancelModeTasks()
        teardownObservers()
        deactivateUI(animated: false)
        isActive = false
        state = .idle
    }

    func drain() async {
        await scanCoordinator.drain()
        while !selectionTasks.isEmpty || !validationTasks.isEmpty {
            let pending = Array(selectionTasks.values) + Array(validationTasks.values)
            for task in pending {
                await task.value
            }
        }
    }

    func handleChar(_ char: Character) -> Bool {
        guard isActive, case .selecting = state, let matcher else {
            return false
        }

        let result = matcher.addChar(char)

        switch result {
        case .partial:
            overlayWindow?.showHints(
                elements,
                typed: matcher.typedChars,
                hintLabelScale: CGFloat(settings.hintLabelScale)
            )

        case let .exactMatch(element):
            logInfo(.scrollMode, "Scroll target selected")
            selectTarget(element)

        case .noMatch:
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "", hintLabelScale: CGFloat(settings.hintLabelScale))
        }

        return true
    }

    func handleBackspace() -> Bool {
        guard isActive, case .selecting = state, let matcher else {
            return false
        }
        guard !matcher.typedChars.isEmpty else {
            return false
        }

        matcher.removeLastChar()
        overlayWindow?.showHints(elements, typed: matcher.typedChars, hintLabelScale: CGFloat(settings.hintLabelScale))
        return true
    }

    // MARK: - Private

    private enum State {
        case idle
        case selecting
        case validating(TargetSnapshot)
        case scrolling(point: CGPoint, frame: CGRect, target: TargetSnapshot)
    }

    private let settings: SettingsProviding
    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let scanCoordinator = LatestScanCoordinator()
    private var state: State = .idle

    private var overlayWindow: ScrollHintOverlayWindow?
    private var highlightOverlay: ScrollHighlightOverlay?
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []
    private var currentSelectionTaskID: UUID?
    private var selectionTasks: [UUID: Task<Void, Never>] = [:]
    private var currentValidationTaskID: UUID?
    private var validationTasks: [UUID: Task<Void, Never>] = [:]

    // Observers
    private var appSwitchObserver: NSObjectProtocol?
    private var validationTimer: DispatchSourceTimer?

    // MARK: - Scan Results

    private func handleScanResults(_ scanned: [HintableElement]) {
        if scanned.isEmpty {
            logInfo(.scrollMode, "No scroll areas found")
            deactivate()
            delegate?.scrollModeDidCancel()
            return
        }

        if scanned.count == 1 {
            logInfo(.scrollMode, "Auto-selecting single scroll area")
            elements = scanned
            selectTarget(scanned[0])
            return
        }

        // Multiple results — show hints with centered labels
        elements = scanned
        matcher = HintMatcher(elements: elements)
        overlayWindow = ScrollHintOverlayWindow()
        overlayWindow?.showHints(elements, hintLabelScale: CGFloat(settings.hintLabelScale))
        delegate?.scrollModeDidActivate()

        logInfo(.scrollMode, "Showing \(elements.count) scroll area hints")
    }

    // MARK: - Target Selection

    private func selectTarget(_ element: HintableElement) {
        overlayWindow?.dismiss()
        overlayWindow = nil
        matcher = nil
        cancelCurrentSelectionTask()
        state = .validating(element.target)

        let taskID = UUID()
        let task = Task { [weak self, access] in
            let result = await access.perform(TargetOperationRequest(
                target: element.target,
                operation: .validate,
                deadline: ContinuousClock().now.advanced(by: .seconds(1))
            ))
            guard let self else {
                return
            }
            defer {
                selectionTasks[taskID] = nil
                if currentSelectionTaskID == taskID {
                    currentSelectionTaskID = nil
                }
            }
            guard !Task.isCancelled,
                  isActive,
                  case let .validating(currentTarget) = state,
                  currentTarget.id == element.target.id
            else {
                return
            }
            guard case let .valid(frame) = result else {
                logInfo(.scrollMode, "Scroll target no longer valid")
                delegate?.scrollModeDidCancel()
                return
            }

            let point = clampToScreen(CGPoint(x: frame.midX, y: frame.midY))
            state = .scrolling(point: point, frame: frame, target: element.target)
            highlightOverlay = ScrollHighlightOverlay()
            highlightOverlay?.showHighlight(frame: frame, animated: settings.animationsEnabled)
            startValidationTimer()
            delegate?.scrollModeDidSelectTarget()
        }
        selectionTasks[taskID] = task
        currentSelectionTaskID = taskID
    }

    // MARK: - Target Validation

    private func startValidationTimer() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: .seconds(2), leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            self?.validateTarget()
        }
        timer.resume()
        validationTimer = timer
    }

    private func validateTarget() {
        guard case let .scrolling(_, _, target) = state else {
            return
        }

        cancelCurrentValidationTask()
        let taskID = UUID()
        let task = Task { [weak self, access] in
            let result = await access.perform(TargetOperationRequest(
                target: target,
                operation: .validate,
                deadline: ContinuousClock().now.advanced(by: .seconds(1))
            ))
            guard let self else {
                return
            }
            defer {
                validationTasks[taskID] = nil
                if currentValidationTaskID == taskID {
                    currentValidationTaskID = nil
                }
            }
            guard !Task.isCancelled, isActive, case let .scrolling(_, _, currentTarget) = state,
                  currentTarget.id == target.id
            else {
                return
            }
            switch result {
            case let .valid(frame):
                let point = clampToScreen(CGPoint(x: frame.midX, y: frame.midY))
                state = .scrolling(point: point, frame: frame, target: target)
            case .performed:
                break
            case .staleTarget,
                 .unsupported:
                logInfo(.scrollMode, "Scroll target no longer valid")
                delegate?.scrollModeDidCancel()
            }
        }
        validationTasks[taskID] = task
        currentValidationTaskID = taskID
    }

    // MARK: - App Switch Observer

    private func setupAppSwitchObserver() {
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, isActive else {
                return
            }
            logInfo(.scrollMode, "App switched, cancelling scroll mode")
            delegate?.scrollModeDidCancel()
        }
    }

    // MARK: - Cleanup

    private func teardownObservers() {
        if let observer = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appSwitchObserver = nil
        }
        validationTimer?.cancel()
        validationTimer = nil
    }

    private func cancelModeTasks() {
        selectionTasks.values.forEach { $0.cancel() }
        validationTasks.values.forEach { $0.cancel() }
        currentSelectionTaskID = nil
        currentValidationTaskID = nil
    }

    private func cancelCurrentSelectionTask() {
        guard let currentSelectionTaskID else {
            return
        }
        selectionTasks[currentSelectionTaskID]?.cancel()
        self.currentSelectionTaskID = nil
    }

    private func cancelCurrentValidationTask() {
        guard let currentValidationTaskID else {
            return
        }
        validationTasks[currentValidationTaskID]?.cancel()
        self.currentValidationTaskID = nil
    }

    private func deactivateUI(animated: Bool) {
        overlayWindow?.dismiss()
        overlayWindow = nil
        highlightOverlay?.dismiss(animated: animated)
        highlightOverlay = nil
        matcher = nil
        elements = []
    }

    private func clampToScreen(_ point: CGPoint) -> CGPoint {
        ScreenGeometry.clampToClosestScreen(point)
    }
}
