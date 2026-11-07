//
//  mouselessApp.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

// MARK: - MouselessMain

/// Entry point. A test host gets an inert app: no `AppDelegate`, so no menu bar item, runtime, event tap, setup
/// guide or permission prompt while XCTest runs inside the bundle (ADR 0010).
@main
enum MouselessMain {
    static func main() {
        switch LaunchContext.current {
        case .application:
            MouselessApp.main()
        case .testHost:
            TestHostApp.main()
        }
    }
}

// MARK: - MouselessApp

struct MouselessApp: App {
    // MARK: - Lifecycle

    init() {
        // Prevent default window from appearing for menu bar app
        NSApp?.setActivationPolicy(.accessory)
    }

    // MARK: - Internal

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Empty Settings scene: the real window is `SettingsWindowManager` (resizable, sidebar, ADR 0012).
        Settings {
            EmptyView()
        }
        .commands {
            // ⌘, (from the popover or any Mouseless window) opens our window, not the empty scene.
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "Settings…")) {
                    SettingsWindowManager.shared.showSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

// MARK: - TestHostApp

/// Keeps the NSApplication run loop XCTest needs (the test bundle loads after launch) and nothing else.
struct TestHostApp: App {
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
