//
//  SettingsWindowManager.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import AppKit
import SwiftUI

// MARK: - SettingsWindowState

/// Persists the Settings window frame and the last page in the Mouseless defaults store (ADR 0012) instead of
/// `setFrameAutosaveName` (which always writes the standard store), so tests can use their own suite.
struct SettingsWindowState {
    // MARK: - Internal

    static let defaultContentSize = NSSize(width: 780, height: 580)
    static let minimumContentSize = NSSize(width: 640, height: 440)

    let defaults: UserDefaults

    var lastSection: SettingsSection {
        get {
            defaults.string(forKey: Key.lastSection).flatMap(SettingsSection.init(rawValue:)) ?? .general
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Key.lastSection)
        }
    }

    /// `NSWindow.frameDescriptor`, or nil before the first close.
    var frameDescriptor: String? {
        get {
            defaults.string(forKey: Key.frame)
        }
        nonmutating set {
            defaults.set(newValue, forKey: Key.frame)
        }
    }

    // MARK: - Private

    private enum Key {
        static let lastSection = "settingsWindowLastSection"
        static let frame = "settingsWindowFrame"
    }
}

// MARK: - SettingsWindowManager

/// Opens the one Settings window. The window and its SwiftUI hierarchy exist only while it is open; closing releases
/// both (no background work, ADR 0012). Resizable with a minimum size; frame and page are restored next time.
final class SettingsWindowManager: NSObject, NSWindowDelegate {
    // MARK: - Internal

    static let shared = SettingsWindowManager()

    /// Set by `AppDelegate`; Settings → General shows the on/off switch only when present.
    var statusModel: MouselessStatusModel?
    var state = SettingsWindowState(defaults: .mouseless)

    var isOpen: Bool {
        window != nil
    }

    func showSettings(section: SettingsSection? = nil) {
        if let window {
            if let section {
                navigation?.select(section)
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let interval = UIInstrumentation.begin(.settings)
        let navigation = SettingsNavigation(section: section ?? state.lastSection)
        let store = SettingsStore()
        let hosting = InstrumentedHostingController(
            rootView: SettingsWindowContent(navigation: navigation, store: store, statusModel: statusModel)
        )
        hosting.openInterval = interval
        hosting.sceneBridgingOptions = [.toolbars, .title]
        hosting.sizingOptions = []

        let newWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsWindowState.defaultContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.contentViewController = hosting
        newWindow.title = String(localized: "Mouseless Settings")
        newWindow.toolbarStyle = .unified
        newWindow.isReleasedWhenClosed = false
        newWindow.contentMinSize = SettingsWindowState.minimumContentSize
        newWindow.setContentSize(SettingsWindowState.defaultContentSize)
        newWindow.delegate = self
        if let frame = state.frameDescriptor {
            newWindow.setFrame(from: frame)
        } else {
            newWindow.center()
        }
        window = newWindow
        self.navigation = navigation

        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else {
            return
        }
        state.frameDescriptor = closing.frameDescriptor
        if let navigation {
            state.lastSection = navigation.section
        }
        closing.delegate = nil
        // Release the hierarchy now; AppKit may keep the window object around a little longer.
        closing.contentViewController = nil
        window = nil
        navigation = nil
    }

    // MARK: - Private

    private var window: NSWindow?
    private var navigation: SettingsNavigation?
}
