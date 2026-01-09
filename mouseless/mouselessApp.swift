//
//  mouselessApp.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

@main
struct MouselessApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        // Prevent default window from appearing for menu bar app
        NSApp?.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        // Empty Settings scene - actual settings use SettingsWindowManager
        // This avoids layout recursion warnings from SwiftUI's Settings scene
        Settings {
            EmptyView()
        }
    }
}
