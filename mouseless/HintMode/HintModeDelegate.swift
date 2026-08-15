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

    func activate() {
        logInfo(.hintMode, "Activating")

        // Clean up any existing overlay first
        overlayWindow?.dismiss()
        overlayWindow = nil

        isActive = true
        setupAppSwitchObserver()

        guard let application = workspace.frontmostApplication() else {
            cancel()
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
        selectionTasks.values.forEach { $0.cancel() }
        currentSelectionTaskID = nil
        removeAppSwitchObserver()

        if Thread.isMainThread {
            performDeactivation()
        } else {
            DispatchQueue.main.sync {
                performDeactivation()
            }
        }
    }

    func drain() async {
        await scanCoordinator.drain()
        while !selectionTasks.isEmpty {
            let pending = Array(selectionTasks.values)
            for task in pending {
                await task.value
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
    private var currentSelectionTaskID: UUID?
    private var selectionTasks: [UUID: Task<Void, Never>] = [:]
    private var appSwitchObserver: NSObjectProtocol?

    private func select(_ element: HintableElement) {
        scanCoordinator.cancel()
        performDeactivation()

        if let currentSelectionTaskID {
            selectionTasks[currentSelectionTaskID]?.cancel()
        }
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
            guard !Task.isCancelled else {
                return
            }
            guard case let .valid(frame) = result else {
                delegate?.hintModeDidCancel()
                return
            }

            let point = CGPoint(x: frame.midX, y: frame.midY)
            delegate?.hintModeDidSelectElement(at: point)
        }
        selectionTasks[taskID] = task
        currentSelectionTaskID = taskID
    }

    private func showElements(_ scannedElements: [HintableElement]) {
        elements = scannedElements

        if elements.isEmpty {
            logWarn(.hintMode, "No clickable elements found")
            cancel()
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
            guard let self, isActive || !selectionTasks.isEmpty else {
                return
            }
            cancel()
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

        logInfo(.hintMode, "Deactivated")
    }

    private func cancel() {
        deactivate()
        delegate?.hintModeDidCancel()
    }
}
