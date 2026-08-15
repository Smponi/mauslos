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

        if !trusted {
            logWarn(.accessibility, "Not trusted - showing onboarding")
            showOnboarding()
        } else {
            logInfo(.accessibility, "Trusted - starting event tap")
        }

        // Defer all UI creation to next run loop to avoid layout recursion
        DispatchQueue.main.async { [self] in
            setupRuntime()
            if trusted {
                startRuntime()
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
    private var popover: NSPopover?
    private var runtime: MouselessRuntime?
    private var transitionTask: Task<Void, Never>?
    private var transitionGeneration: UInt64 = 0
    private var settingsObservers: [NSObjectProtocol] = []
    private var axObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: "Mouseless")
            button.action = #selector(togglePopover)
        }

        let menuPopover = NSPopover()
        menuPopover.contentSize = NSSize(width: 280, height: 200)
        menuPopover.behavior = .transient
        popover = menuPopover
        // Defer popover content creation to avoid layout recursion during app launch
        // Content will be created on first toggle
    }

    @objc
    private func togglePopover() {
        guard let button = statusItem?.button, let popover else {
            return
        }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            updatePopoverContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func updatePopoverContent() {
        popover?.contentViewController = NSHostingController(
            rootView: MenuBarView(
                runtimeState: runtime?.state ?? .disabled,
                onToggle: { [weak self] in self?.toggleMouseless() },
                onQuit: { NSApp.terminate(nil) }
            )
        )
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
                await runtime.stop(reason: .appDisabled)
            } else if case .failed = runtime.state {
                await runtime.stop(reason: .appDisabled)
            } else if runtime.state == .disabled {
                let result = await runtime.start()
                if case .failed(.eventTapUnavailable) = result {
                    self?.showPermissionAlert()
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
            cache: HintCacheManager.shared,
            presentation: MouselessRuntimePresentation()
        )
        runtime.onStateChange = { [weak self] _ in
            self?.updatePopoverContent()
        }
        self.runtime = runtime
    }

    private func startRuntime() {
        guard transitionTask == nil, let runtime else {
            return
        }
        transitionGeneration &+= 1
        let expectedGeneration = transitionGeneration
        transitionTask = Task { @MainActor [weak self] in
            defer {
                self?.finishTransition(generation: expectedGeneration)
            }
            let result = await runtime.start()
            if case .failed(.eventTapUnavailable) = result {
                self?.showPermissionAlert()
            }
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

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Mouseless Couldn't Start"
        alert.informativeText =
            "The keyboard event tap couldn't be created. This usually means a required permission " +
            "hasn't been granted yet.\n\n" +
            "Grant Accessibility access in System Settings, then relaunch Mouseless. " +
            "If Accessibility is already granted, also check Input Monitoring."
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Open Input Monitoring")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            AccessibilityManager.openAccessibilitySettings()

        case .alertSecondButtonReturn:
            AccessibilityManager.openInputMonitoringSettings()

        default:
            break
        }
    }

    private func showOnboarding() {
        // Defer window creation to avoid layout recursion during app launch
        DispatchQueue.main.async {
            let window = OnboardingWindow()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Accessibility Observer

    private func setupAccessibilityObserver() {
        axObserver = AccessibilityManager.observeAccessibilityChanges { [weak self] isTrusted in
            guard let self else {
                return
            }
            if !isTrusted {
                logWarn(.accessibility, "Accessibility permission revoked — stopping event tap")
                pauseForAccessibilityRevocation()
            }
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

            let alert = NSAlert()
            alert.messageText = "Mouseless Paused"
            alert.informativeText =
                "Accessibility permission was revoked. Re-grant it in System Settings, then relaunch Mouseless."
            alert.addButton(withTitle: "Open Accessibility Settings")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                AccessibilityManager.openAccessibilitySettings()
            }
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
            forName: .vimIndicatorSettingChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runtime?.refreshPresentation()
            }
        }
        settingsObservers.append(vimObserver)
    }
}
