import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var eventTapManager: EventTapManager!
    private var statusOverlay: StatusOverlay!
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        statusOverlay = StatusOverlay()
        
        let trusted = AccessibilityManager.checkAccess()
        
        if !trusted {
            print("⚠️ Not trusted – requesting access")
            AccessibilityManager.requestAccess()
            showOnboarding()
        } else {
            print("✅ Already trusted – starting event tap")
            startEventTap()
        }
    }
    
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: "Mouseless")
            button.action = #selector(togglePopover)
        }
        
        popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 200)
        popover.behavior = .transient
        updatePopoverContent()
    }
    
    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        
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
        } else {
            startEventTap()
        }
        updatePopoverContent()
    }
    
    private func startEventTap() {
        eventTapManager = EventTapManager(
            onActiveStateChange: { [weak self] isActive in
                DispatchQueue.main.async {
                    self?.statusOverlay.setActive(isActive)
                }
            },
            onActionExecuted: { [weak self] action, keyCode in
                self?.statusOverlay.logAction(action, keyCode: keyCode)
            }
        )
        eventTapManager.start()
    }
    
    private func showOnboarding() {
        let window = OnboardingWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
