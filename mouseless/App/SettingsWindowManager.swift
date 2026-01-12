//
//  SettingsWindowManager.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import AppKit
import SwiftUI

class SettingsWindowManager {
    // MARK: - Internal

    static let shared = SettingsWindowManager()

    func showSettings() {
        // Falls das Fenster bereits offen ist, bring es in den Vordergrund
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Neues SwiftUI View für das Fenster
        let settingsView = SettingsView()

        // Erstelle das NSWindow
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 450),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        newWindow.title = "Mouseless Settings"
        newWindow.center()
        newWindow.isReleasedWhenClosed = false // Wichtig, damit wir die Referenz kontrollieren
        newWindow.contentView = NSHostingView(rootView: settingsView)

        window = newWindow

        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Listener für das Schließen des Fensters, um die Referenz zu leeren
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: newWindow,
            queue: .main
        ) { [weak self] _ in
            self?.window = nil
        }
    }

    // MARK: - Private

    private var window: NSWindow?
}
