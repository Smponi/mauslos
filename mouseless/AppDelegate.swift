import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Lifecycle

    deinit {
        settingsObservers.forEach {NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - Internal

    func applicationDidFinishLaunching(_: Notification) {
        setupMenuBar()
        setupSettingsObservers()

        let trusted = AccessibilityManager.checkAccess()

        if !trusted {
            logWarn(.accessibility, "Not trusted - requesting access")
            AccessibilityManager.requestAccess()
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

    // MARK: - Private

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var eventTapManager: EventTapManager!
    private var statusOverlay: StatusOverlay!
    private var vimIndicator: VIMIndicatorWindow?
    private var settingsObservers: [NSObjectProtocol] = []

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: "Mouseless")
            button.action = #selector(togglePopover)
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 200)
        popover.behavior = .transient
        // Defer popover content creation to avoid layout recursion during app launch
        // Content will be created on first toggle
    }

    @objc
    private func togglePopover() {
        guard let button = statusItem.button else {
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
        popover.contentViewController = NSHostingController(rootView: MenuBarView(
            isEnabled: eventTapManager?.isRunning ?? false,
            onToggle: { [weak self] in self?.toggleMouseless() },
            onQuit: { NSApp.terminate(nil) }
        ))
    }

    private func toggleMouseless() {
        if eventTapManager?.isRunning == true {
            eventTapManager?.stop()
            statusOverlay.hide()
            vimIndicator?.hide()
        } else {
            startEventTap()
        }
        updatePopoverContent()
    }

    private func startEventTap() {
        eventTapManager = EventTapManager(
            onActionExecuted: { [weak self] action, keyCode in
                guard UserSettings.shared.showDebugOverlay else {
                    return
                }
                self?.statusOverlay.logAction(action, keyCode: keyCode)
            }
        )
        if UserSettings.shared.showDebugOverlay {
            statusOverlay.setActive(true)
        }

        // Setup VIM mode indicator if enabled
        setupVIMIndicator()

        // Start hint pre-caching for faster hint mode
        HintCacheManager.shared.startWatching()

        eventTapManager.start()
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
