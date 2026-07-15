import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Lifecycle

    deinit {
        eventTapManager?.stop(reason: .ownerDeinitialized)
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
            statusOverlay = StatusOverlay()
            if trusted {
                startEventTap()
            }
        }
    }

    @objc
    func openSettings() {
        SettingsWindowManager.shared.showSettings()
    }

    func applicationWillTerminate(_: Notification) {
        eventTapManager?.stop(reason: .appTermination)
    }

    // MARK: - Private

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var eventTapManager: EventTapManager?
    private var statusOverlay: StatusOverlay?
    private var vimIndicator: VIMIndicatorWindow?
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
                isEnabled: eventTapManager?.isRunning ?? false,
                onToggle: { [weak self] in self?.toggleMouseless() },
                onQuit: { NSApp.terminate(nil) }
            )
        )
    }

    private func toggleMouseless() {
        if eventTapManager?.isRunning == true {
            eventTapManager?.stop(reason: .appDisabled)
            statusOverlay?.hide()
            vimIndicator?.hide()
        } else {
            startEventTap()
        }
        updatePopoverContent()
    }

    private func startEventTap() {
        let manager = EventTapManager { [weak self] action, keyCode in
            guard UserSettings.shared.showDebugOverlay else {
                return
            }
            self?.statusOverlay?.logAction(action, keyCode: keyCode)
        }
        eventTapManager = manager
        if UserSettings.shared.showDebugOverlay {
            statusOverlay?.setActive(true)
        }

        // Setup VIM mode indicator if enabled
        setupVIMIndicator()

        // Start hint pre-caching for faster hint mode
        HintCacheManager.shared.startWatching()

        if !manager.start() {
            showPermissionAlert()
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

    private func setupVIMIndicator() {
        let settings = UserSettings.shared
        if settings.vimModeEnabled && settings.vimModeConfig.indicatorEnabled {
            vimIndicator = VIMIndicatorWindow()
            vimIndicator?.show()
        } else {
            vimIndicator?.hide()
            vimIndicator = nil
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
                eventTapManager?.stop(reason: .accessibilityPermissionRevoked)
                let alert = NSAlert()
                alert.messageText = "Mouseless Paused"
                alert.informativeText = "Accessibility permission was revoked. Re-grant it in System Settings, then relaunch Mouseless."
                alert.addButton(withTitle: "Open Accessibility Settings")
                alert.addButton(withTitle: "Cancel")
                alert.alertStyle = .warning
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn {
                    AccessibilityManager.openAccessibilitySettings()
                }
            }
        }
    }

    private func setupSleepObserver() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.eventTapManager?.cancelActiveInteraction(reason: .systemSleep)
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
            guard let self, eventTapManager?.isRunning == true else {
                return
            }
            if UserSettings.shared.showDebugOverlay {
                statusOverlay?.setActive(true)
            } else {
                statusOverlay?.hide()
            }
        }
        settingsObservers.append(overlayObserver)

        // VIM indicator toggle
        let vimObserver = NotificationCenter.default.addObserver(
            forName: .vimIndicatorSettingChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, eventTapManager?.isRunning == true else {
                return
            }
            setupVIMIndicator()
        }
        settingsObservers.append(vimObserver)
    }
}
