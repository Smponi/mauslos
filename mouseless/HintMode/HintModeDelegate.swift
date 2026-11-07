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
    func hintModeDidMoveCursor(to point: GlobalPoint)

    /// Called when element is selected and click should be performed
    func hintModeDidSelectElement(at point: GlobalPoint)

    /// Called when hint mode is cancelled (ESC pressed)
    func hintModeDidCancel()
}

// MARK: - HintModeController

class HintModeController: HintModeControlling {
    // MARK: - Lifecycle

    init(
        settings: SettingsProviding = UserSettings.shared,
        access: (any AccessibilityAccessing)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil,
        preparation: HintPreparationController? = nil,
        feedback: (any UserFeedbackPresenting)? = nil
    ) {
        self.settings = settings
        // Injected-access test setups stay windowless unless they pass a presenter explicitly.
        self.feedback = feedback ?? (access == nil ? FeedbackHUD.shared : nil)
        self.access = access ?? AccessibilityRuntime.shared.access
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
        self.preparation = preparation ?? (access == nil ? HintPreparationController(
            access: self.access, workspace: self.workspace, settings: settings,
            observer: AccessibilityRuntime.shared.observer
        ) : nil)
        self.preparation?.onPrepared = { [weak self] snapshot in
            guard let self, !isActive else {
                return
            }
            if overlayWindow == nil {
                overlayWindow = HintOverlay()
            }
            overlayWindow?.showHints(
                snapshot.targets.compactMap(HintableElement.init(target:)),
                hintLabelScale: CGFloat(settings.hintLabelScale), present: false
            )
        }
        self.preparation?.onInvalidated = { [weak self] change in
            guard let self else {
                return
            }
            if change == .context, isActive || currentSelectionTaskID != nil {
                cancel()
            } else if !isActive, currentSelectionTaskID == nil {
                overlayWindow?.hide()
            }
        }
    }

    // MARK: - Internal

    weak var delegate: HintModeDelegate?

    private(set) var isActive = false

    private(set) var lastActivationDuration: Duration?
    var onPresented: (() -> Void)?

    func startPreparation() {
        preparation?.start()
    }

    func stopPreparation() {
        feedback?.dismiss()
        preparation?.stop()
        overlayWindow?.dismiss()
        overlayWindow = nil
    }

    func pausePreparation() {
        preparation?.pause()
    }

    func resumePreparation() {
        preparation?.resume()
    }

    func invalidatePreparation() {
        preparation?.invalidate()
    }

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

        HintActivationInstrumentation.started()
        activationStarted = ContinuousClock().now
        lastActivationDuration = nil
        overlayWindow?.hide()
        preparation?.pause()

        isActive = true
        setupAppSwitchObserver()

        guard let application = workspace.frontmostApplication() else {
            cancel()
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
            scan: { [access, preparation] request in
                if let preparation {
                    return try await preparation.scan(request)
                }
                return try await access.scan(request)
            },
            commit: { [weak self] snapshot in
                guard let self, isActive, preparation?.activationIsCurrent ?? true else {
                    return
                }
                showElements(snapshot.targets.compactMap(HintableElement.init(target:)))
            },
            failure: { [weak self] in
                guard let self else {
                    return
                }
                feedback?.present(HintFeedback.scanFailed(gridKey: gridKeyLabel))
                cancel()
            }
        )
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
        preparation?.resume()
    }

    func drain() async {
        await scanCoordinator.drain()
        await preparation?.drain()
        while !selectionTasks.isEmpty {
            let pending = Array(selectionTasks.values)
            for task in pending {
                await task.value
            }
        }
    }

    // MARK: - Private

    private let preparation: HintPreparationController?
    private let feedback: (any UserFeedbackPresenting)?
    private var activationStarted: ContinuousClock.Instant?
    private let settings: SettingsProviding
    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let scanCoordinator = LatestScanCoordinator()

    private var overlayWindow: HintOverlay?
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []
    private var currentSelectionTaskID: UUID?
    private var selectionTasks: [UUID: Task<Void, Never>] = [:]
    private var appSwitchObserver: NSObjectProtocol?

    /// "⌥ G" when Grid is enabled and bound; suggested as the fallback in feedback.
    private var gridKeyLabel: String? {
        guard settings.gridModeEnabled,
              let keyCode = settings.keyMapping.filter({ $0.value == .gridMode }).keys.min()
        else {
            return nil
        }
        return "\(settings.activationModifiers.displaySymbols) \(KeyCodeHelper.character(for: keyCode))"
    }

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
            guard !Task.isCancelled, preparation?.activationIsCurrent ?? true else {
                return
            }
            guard case let .valid(frame) = result else {
                delegate?.hintModeDidCancel()
                return
            }

            // The validated AX frame is global by contract.
            delegate?.hintModeDidSelectElement(at: GlobalRect(global: frame).center)
        }
        selectionTasks[taskID] = task
        currentSelectionTaskID = taskID
    }

    private func showElements(_ scannedElements: [HintableElement]) {
        elements = scannedElements

        if elements.isEmpty {
            logWarn(.hintMode, "No clickable elements found")
            feedback?.present(HintFeedback.noTargets(gridKey: gridKeyLabel))
            cancel()
            return
        }

        matcher = HintMatcher(elements: elements)
        if overlayWindow == nil {
            overlayWindow = HintOverlay()
        }
        overlayWindow?.showHints(elements, hintLabelScale: CGFloat(settings.hintLabelScale))
        if let activationStarted {
            lastActivationDuration = activationStarted.duration(to: ContinuousClock().now)
            HintActivationInstrumentation.submitted(
                duration: lastActivationDuration ?? .zero,
                prepared: preparation?.lastActivationUsedPreparation ?? false
            )
        }
        onPresented?()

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
            window.hide()
        } else {
            logWarn(.hintMode, "performDeactivation: overlayWindow is nil!")
        }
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

// MARK: - HintFeedback

enum HintFeedback {
    static func noTargets(gridKey: String?) -> UserFeedback {
        UserFeedback(
            symbolName: "eye.slash",
            title: String(localized: "No clickable elements found"),
            detail: gridKey.map { String(localized: "Try Grid instead: \($0)") }
        )
    }

    static func scanFailed(gridKey: String?) -> UserFeedback {
        UserFeedback(
            symbolName: "exclamationmark.triangle",
            title: String(localized: "This app didn't respond"),
            detail: gridKey.map { String(localized: "Try Grid instead: \($0)") }
                ?? String(localized: "Its accessibility information is unavailable right now.")
        )
    }
}
