import Cocoa
import SwiftUI

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Lifecycle

    deinit {
        MainActor.assumeIsolated {
            runtime?.quiesceForOwnerDeinitialization()
        }
        transitionTask?.cancel()
        settingsObservers.forEach { NotificationCenter.default.removeObserver($0) }
        if let axObserver {
            DistributedNotificationCenter.default().removeObserver(axObserver)
        }
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
    }

    // MARK: - Internal

    func applicationDidFinishLaunching(_: Notification) {
        setupMenuBar()
        setupSettingsObservers()
        setupAccessibilityObserver()
        setupSleepObserver()

        let trusted = AccessibilityManager.checkAccess()
        let launchOptions = OnboardingLaunchOptions(defaults: .mouseless)
        logInfo(.accessibility, trusted ? "Trusted - starting event tap" : "Not trusted - showing onboarding")

        // Defer all UI creation to next run loop to avoid layout recursion
        DispatchQueue.main.async { [self] in
            setupRuntime()
            if launchOptions.forceOnboarding || !trusted || !UserSettings.shared.onboardingCompleted {
                showOnboarding(startingAt: launchOptions.initialStep ?? .welcome)
            } else {
                ActivationChangeNotice.announceOnceIfPending()
            }
            if trusted {
                Task { @MainActor [weak self] in
                    await self?.startOrShowPermissionHelp()
                }
            }
        }
    }

    @objc
    func openSettings() {
        SettingsWindowManager.shared.showSettings()
    }

    func applicationWillTerminate(_: Notification) {
        runtime?.quiesceForTermination()
    }

    // MARK: - Private

    private var statusItem: NSStatusItem?
    private var popoverController: MenuBarPopoverController?
    private let statusModel = MouselessStatusModel()
    private var runtime: MouselessRuntime?
    private var transitionTask: Task<Void, Never>?
    private var transitionGeneration: UInt64 = 0
    private var settingsObservers: [NSObjectProtocol] = []
    private var axObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var permissionFlow: PermissionFlow?
    private var onboardingWindow: OnboardingWindow?
    /// Set when the user disables Mouseless from the menu; suppresses automatic (re)starts.
    private var isPausedByUser = false

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.action = #selector(togglePopover)
            button.target = self
        }
        statusModel.onToggle = { [weak self] in self?.toggleMouseless() }
        statusModel.onShowSetup = { [weak self] in self?.showOnboarding(startingAt: .permission) }
        statusModel.onShowSetupGuide = { [weak self] in self?.showOnboarding(startingAt: .welcome) }
        SettingsWindowManager.shared.statusModel = statusModel
        popoverController = MenuBarPopoverController(
            model: statusModel,
            actions: MenuBarActions(
                openSettings: { SettingsWindowManager.shared.showSettings() },
                showSetup: { [weak self] in self?.showOnboarding(startingAt: .welcome) },
                grantAccess: { [weak self] in self?.showOnboarding(startingAt: .permission) },
                quit: { NSApp.terminate(nil) }
            )
        )
        observeStatus()
    }

    @objc
    private func togglePopover() {
        guard let button = statusItem?.button else {
            return
        }
        popoverController?.toggle(relativeTo: button)
    }

    /// Re-arms itself: the status item follows runtime and permission changes without polling.
    private func observeStatus() {
        let status = withObservationTracking {
            statusModel.status
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeStatus()
            }
        }
        updateStatusItem(status)
    }

    private func updateStatusItem(_ status: MenuBarStatus) {
        guard let button = statusItem?.button else {
            return
        }
        let image = NSImage(systemSymbolName: status.symbolName, accessibilityDescription: status.accessibilityLabel)
        image?.isTemplate = true
        button.image = image
        button.setAccessibilityLabel(status.accessibilityLabel)
        button.toolTip = status.accessibilityLabel
    }

    private func toggleMouseless() {
        guard transitionTask == nil, let runtime else {
            return
        }
        transitionGeneration &+= 1
        let expectedGeneration = transitionGeneration
        transitionTask = Task { @MainActor [weak self] in
            defer {
                self?.finishTransition(generation: expectedGeneration)
            }
            if runtime.state == .running {
                self?.isPausedByUser = true
                await runtime.stop(reason: .appDisabled)
            } else if case .failed = runtime.state {
                self?.isPausedByUser = true
                await runtime.stop(reason: .appDisabled)
            } else if runtime.state == .disabled {
                self?.isPausedByUser = false
                let result = await runtime.start()
                if case .failed(.eventTapUnavailable) = result {
                    self?.showOnboarding(startingAt: .permission)
                }
            }
        }
    }

    private func setupRuntime() {
        let runtime = MouselessRuntime(
            makeInput: { [weak self] in
                EventTapManager(
                    onActionExecuted: { [weak self] action, keyCode in
                        self?.runtime?.logAction(action, keyCode: keyCode)
                    },
                    onUnexpectedStop: { [weak self] in
                        self?.stopAfterUnexpectedTapFailure()
                    }
                )
            },
            presentation: MouselessRuntimePresentation()
        )
        runtime.onStateChange = { [weak self] state in
            self?.statusModel.runtimeState = state
        }
        self.runtime = runtime
        permissionFlow = PermissionFlow(
            isTrusted: { AccessibilityManager.checkAccess() },
            isRuntimeRunning: { [weak self] in self?.runtime?.state == .running },
            startRuntime: { [weak self] in
                guard let self else {
                    return .failed(.transitionCancelled)
                }
                return await startRuntime()
            }
        )
        statusModel.permissionFlow = permissionFlow
    }

    /// Single start path. Joins the transition guard so menu toggles and permission polling never overlap.
    private func startRuntime() async -> MouselessRuntimeStartResult {
        guard transitionTask == nil, let runtime else {
            return .failed(.transitionCancelled)
        }
        transitionGeneration &+= 1
        let expectedGeneration = transitionGeneration
        let start = Task { @MainActor in await runtime.start() }
        transitionTask = Task { _ = await start.value }
        let result = await start.value
        finishTransition(generation: expectedGeneration)
        return result
    }

    /// Launch with trust already granted: start immediately; open setup help only when the tap cannot be created.
    private func startOrShowPermissionHelp() async {
        guard let permissionFlow else {
            return
        }
        await permissionFlow.refresh()
        if permissionFlow.stage != .ready {
            showOnboarding(startingAt: .permission)
        }
    }

    private func stopAfterUnexpectedTapFailure() {
        guard let runtime else {
            return
        }
        transitionTask?.cancel()
        transitionGeneration &+= 1
        let expectedGeneration = transitionGeneration
        transitionTask = Task { @MainActor [weak self] in
            await runtime.stop(reason: .eventTapFailure)
            self?.finishTransition(generation: expectedGeneration)
        }
    }

    private func showOnboarding(startingAt step: OnboardingStep) {
        guard let permissionFlow else {
            return
        }
        if let onboardingWindow {
            onboardingWindow.show(step: step)
            return
        }
        let window = OnboardingWindow(
            permissionFlow: permissionFlow,
            initialStep: step,
            onFinish: { [weak self] in
                UserSettings.shared.onboardingCompleted = true
                self?.onboardingWindow = nil
            },
            onClose: { [weak self] in
                self?.onboardingWindow = nil
            }
        )
        onboardingWindow = window
        window.show(step: step)
    }

    // MARK: - Accessibility Observer

    private func setupAccessibilityObserver() {
        axObserver = AccessibilityManager.observeAccessibilityChanges { [weak self] isTrusted in
            guard let self else {
                return
            }
            if isTrusted {
                resumeAfterAccessibilityGrant()
            } else {
                logWarn(.accessibility, "Accessibility permission revoked — stopping event tap")
                pauseForAccessibilityRevocation()
            }
        }
    }

    private func resumeAfterAccessibilityGrant() {
        guard !isPausedByUser, runtime?.state == .disabled, let permissionFlow else {
            return
        }
        logInfo(.accessibility, "Accessibility granted — starting without relaunch")
        Task { @MainActor in
            await permissionFlow.refresh()
        }
    }

    private func pauseForAccessibilityRevocation() {
        transitionTask?.cancel()
        transitionGeneration &+= 1
        let expectedGeneration = transitionGeneration
        transitionTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            await runtime?.stop(reason: .accessibilityPermissionRevoked)
            finishTransition(generation: expectedGeneration)
            await permissionFlow?.refresh()
            // Non-modal: the setup window polls and resumes Mouseless as soon as access is back.
            showOnboarding(startingAt: .permission)
        }
    }

    private func finishTransition(generation expectedGeneration: UInt64) {
        guard transitionGeneration == expectedGeneration else {
            return
        }
        transitionTask = nil
    }

    private func setupSleepObserver() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runtime?.handleSystemSleep()
            }
        }
    }

    // MARK: - Settings Observers

    private func setupSettingsObservers() {
        // Debug overlay toggle
        let overlayObserver = NotificationCenter.default.addObserver(
            forName: .debugOverlaySettingChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runtime?.refreshPresentation()
            }
        }
        settingsObservers.append(overlayObserver)

        // VIM indicator toggle
        let vimObserver = NotificationCenter.default.addObserver(
            forName: .vimSettingsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.runtime?.settingsDidChange()
            }
        }
        settingsObservers.append(vimObserver)
    }
}
