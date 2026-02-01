import ApplicationServices
import Cocoa

// MARK: - ScrollModeControlling

protocol ScrollModeControlling: AnyObject {
    var delegate: ScrollModeDelegate? { get set }
    var isActive: Bool { get }
    /// Non-nil when a scroll target has been selected; events should target this point.
    var scrollTargetPoint: CGPoint? { get }

    func activate()
    func deactivate()

    /// Feed a hint character. Returns true if consumed.
    func handleChar(_ char: Character) -> Bool

    /// Handle backspace in hint selection. Returns true if consumed.
    func handleBackspace() -> Bool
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

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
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
            return point
        default:
            return nil
        }
    }

    func activate() {
        logInfo(.scrollMode, "Activating scroll mode")

        deactivateUI()
        teardownObservers()

        isActive = true
        state = .selecting

        setupAppSwitchObserver()

        Task {
            let elements = await scanner.scanScrollAreas()

            await MainActor.run {
                guard self.isActive, case .selecting = self.state else { return }
                self.handleScanResults(elements)
            }
        }
    }

    func deactivate() {
        logInfo(.scrollMode, "Deactivating scroll mode")
        deactivateUI()
        teardownObservers()
        isActive = false
        state = .idle
    }

    func handleChar(_ char: Character) -> Bool {
        guard isActive, case .selecting = state, let matcher else { return false }

        let result = matcher.addChar(char)

        switch result {
        case .partial:
            overlayWindow?.showHints(elements, typed: matcher.typedChars, hintLabelScale: CGFloat(settings.hintLabelScale))

        case let .exactMatch(element):
            logInfo(.scrollMode, "Selected scroll area: \(element.hint) at \(element.centerPoint)")
            selectTarget(element)

        case .noMatch:
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "", hintLabelScale: CGFloat(settings.hintLabelScale))
        }

        return true
    }

    func handleBackspace() -> Bool {
        guard isActive, case .selecting = state, let matcher else { return false }
        guard !matcher.typedChars.isEmpty else { return false }

        matcher.removeLastChar()
        overlayWindow?.showHints(elements, typed: matcher.typedChars, hintLabelScale: CGFloat(settings.hintLabelScale))
        return true
    }

    // MARK: - Private

    private enum State {
        case idle
        case selecting
        case scrolling(target: CGPoint, frame: CGRect, elementRef: AXElementRef)
    }

    private let settings: SettingsProviding
    private var state: State = .idle
    private lazy var scanner = ScrollAreaScanner(settings: settings)

    private var overlayWindow: ScrollHintOverlayWindow?
    private var highlightOverlay: ScrollHighlightOverlay?
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []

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
        // Dismiss hints
        overlayWindow?.dismiss()
        overlayWindow = nil
        matcher = nil

        let target = clampToScreen(element.centerPoint)
        let frame = element.frame
        state = .scrolling(target: target, frame: frame, elementRef: element.elementRef)

        // Show highlight around target area
        highlightOverlay = ScrollHighlightOverlay()
        highlightOverlay?.showHighlight(frame: frame, animated: settings.animationsEnabled)

        // Start periodic target validation
        startValidationTimer()

        delegate?.scrollModeDidSelectTarget()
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
        guard case let .scrolling(_, _, elementRef) = state else { return }

        // Check if the AXUIElement is still valid by querying its role
        var roleRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            elementRef.element,
            kAXRoleAttribute as CFString,
            &roleRef
        )

        if result != .success {
            logInfo(.scrollMode, "Target element no longer valid, exiting")
            delegate?.scrollModeDidCancel()
        }
    }

    // MARK: - App Switch Observer

    private func setupAppSwitchObserver() {
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isActive else { return }
            logInfo(.scrollMode, "App switched, cancelling scroll mode")
            self.delegate?.scrollModeDidCancel()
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

    private func deactivateUI() {
        overlayWindow?.dismiss()
        overlayWindow = nil
        highlightOverlay?.dismiss(animated: settings.animationsEnabled)
        highlightOverlay = nil
        matcher = nil
        elements = []
    }

    private func clampToScreen(_ point: CGPoint) -> CGPoint {
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(point)
        }) ?? NSScreen.main else { return point }
        let f = screen.frame
        return CGPoint(
            x: max(f.minX, min(point.x, f.maxX - 1)),
            y: max(f.minY, min(point.y, f.maxY - 1))
        )
    }
}
