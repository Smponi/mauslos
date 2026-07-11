//
//  HintModeDelegate.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa

// MARK: - HintModeDelegate

protocol HintModeDelegate: AnyObject {
    /// Called when cursor should move to element position (no click yet)
    func hintModeDidMoveCursor(to point: CGPoint)

    /// Called when element is selected and click should be performed
    func hintModeDidSelectElement(at point: CGPoint)

    /// Called when hint mode is cancelled (ESC pressed)
    func hintModeDidCancel()

    // MARK: - Drag Operations

    /// Called when drag should start (mouseDown at current position)
    func hintModeDidStartDrag()

    /// Called when drag should complete (move to point, then mouseUp)
    func hintModeDidCompleteDrag(at point: CGPoint)

    /// Called when drag is cancelled (mouseUp at current position)
    func hintModeDidCancelDrag()
}

// MARK: - HintModeController

class HintModeController: HintModeControlling {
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

    // MARK: - Internal

    weak var delegate: HintModeDelegate?

    private(set) var isActive = false
    private(set) var isDragMode = false // True when started via drag hotkey

    // MARK: - Public Interface

    func handleBackspace() -> Bool {
        guard isActive, let matcher else {
            return false
        }

        if matcher.typedChars.isEmpty {
            return false
        }

        matcher.removeLastChar()
        overlayWindow?.showHints(elements, typed: matcher.typedChars, hintLabelScale: CGFloat(settings.hintLabelScale))
        return true
    }

    func handleChar(_ char: Character) -> Bool {
        guard isActive, let matcher else {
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
            logInfo(.hintMode, "Hint target selected")
            select(element)

        case .noMatch:
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "", hintLabelScale: CGFloat(settings.hintLabelScale))
        }

        return true
    }

    /// Handle action key (Space/Enter) - not used in simplified flow
    func handleActionKey() -> Bool {
        // In simplified flow, action happens automatically on exact match
        false
    }

    func activate(inDragMode: Bool = false) {
        logInfo(.hintMode, "Activating\(inDragMode ? " (drag mode)" : "")")

        // Clean up any existing overlay first
        overlayWindow?.dismiss()
        overlayWindow = nil

        isActive = true
        isDragMode = inDragMode
        setupAppSwitchObserver()

        // In drag mode, mouseDown has already happened at current cursor
        if inDragMode {
            delegate?.hintModeDidStartDrag()
        }

        guard let application = workspace.frontmostApplication() else {
            deactivate()
            return
        }

        let cachedElements = HintCacheManager.shared.getCachedElements(for: application.pid)
        if !cachedElements.isEmpty {
            showElements(cachedElements)
            HintCacheManager.shared.refresh(application: application)
            return
        }

        let makeRequest: LatestScanCoordinator.MakeRequest = { generation in
            ScanRequestFactory.make(
                application: application,
                scope: .hints,
                settings: self.settings,
                generation: generation
            )
        }
        scanCoordinator.start(
            pid: application.pid,
            makeRequest: makeRequest,
            scan: access.scan
        ) { [weak self] snapshot in
            guard let self, isActive else {
                return
            }
            showElements(snapshot.targets.compactMap(HintableElement.init(target:)))
        }
    }

    func handleKey(_ keyCode: UInt16) -> Bool {
        guard isActive else {
            return false
        }

        // Escape cancels
        if keyCode == 0x35 {
            deactivate()
            delegate?.hintModeDidCancel()
            return true
        }

        // Backspace
        if keyCode == 0x33 {
            return handleBackspace()
        }

        // Get character for hint matching
        guard let char = KeyBindings.character(for: keyCode) else {
            return false
        }

        return handleChar(char)
    }

    func deactivate() {
        logInfo(.hintMode, "Deactivating")
        scanCoordinator.cancel()
        selectionTask?.cancel()
        selectionTask = nil
        removeAppSwitchObserver()

        // Cancel any ongoing drag
        if isDragMode {
            delegate?.hintModeDidCancelDrag()
        }

        if Thread.isMainThread {
            performDeactivation()
        } else {
            DispatchQueue.main.sync {
                performDeactivation()
            }
        }
    }

    // MARK: - Private

    private let settings: SettingsProviding
    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let scanCoordinator = LatestScanCoordinator()

    private var overlayWindow: HintOverlayWindow?
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []
    private var selectionTask: Task<Void, Never>?
    private var appSwitchObserver: NSObjectProtocol?

    private func select(_ element: HintableElement) {
        let completesDrag = isDragMode
        isDragMode = false
        scanCoordinator.cancel()
        performDeactivation()

        selectionTask = Task { [weak self] in
            guard let self else {
                return
            }
            let result = await access.perform(TargetOperationRequest(
                target: element.target,
                operation: .validate,
                deadline: ContinuousClock().now.advanced(by: .seconds(1))
            ))
            guard !Task.isCancelled else {
                return
            }
            guard case let .valid(frame) = result else {
                if completesDrag {
                    delegate?.hintModeDidCancelDrag()
                }
                delegate?.hintModeDidCancel()
                return
            }

            let point = CGPoint(x: frame.midX, y: frame.midY)
            if completesDrag {
                delegate?.hintModeDidMoveCursor(to: point)
                delegate?.hintModeDidCompleteDrag(at: point)
                logInfo(.hintMode, "Hint drag completed")
            } else {
                delegate?.hintModeDidSelectElement(at: point)
            }
        }
    }

    private func showElements(_ scannedElements: [HintableElement]) {
        elements = scannedElements

        if elements.isEmpty {
            logWarn(.hintMode, "No clickable elements found")
            deactivate()
            return
        }

        matcher = HintMatcher(elements: elements)
        overlayWindow = HintOverlayWindow()
        overlayWindow?.showHints(elements, hintLabelScale: CGFloat(settings.hintLabelScale))

        logInfo(.hintMode, "Active: \(elements.count) hints")
    }

    private func setupAppSwitchObserver() {
        removeAppSwitchObserver()
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, isActive || selectionTask != nil else {
                return
            }
            deactivate()
            delegate?.hintModeDidCancel()
        }
    }

    private func removeAppSwitchObserver() {
        if let appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver)
            self.appSwitchObserver = nil
        }
    }

    private func performDeactivation() {
        if let window = overlayWindow {
            logInfo(.hintMode, "performDeactivation: dismissing window")
            window.dismiss()
        } else {
            logWarn(.hintMode, "performDeactivation: overlayWindow is nil!")
        }
        overlayWindow = nil

        matcher = nil
        elements = []
        isActive = false
        isDragMode = false

        logInfo(.hintMode, "Deactivated")
    }
}
