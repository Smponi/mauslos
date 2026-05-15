// //  OnboardingWindow.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa
import SwiftUI

// MARK: - OnboardingWindow

class OnboardingWindow: NSWindow {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        title = "Mouseless Setup"
        contentView = NSHostingView(rootView: OnboardingView {
            self.close()
        })
        center()
    }
}

// MARK: - OnboardingView

struct OnboardingView: View {
    // MARK: - Internal

    let onComplete: () -> Void

    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "hand.raised.circle.fill")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("Accessibility Permission Required")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Mouseless needs accessibility access to control your cursor and capture keyboard input.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)

            contentSection
        }
        .padding(32)
        .frame(width: 480, height: 420)
    }

    // MARK: - Private

    @State private var hasAccess = AccessibilityManager.checkAccess()

    private var contentSection: some View {
        Group {
            if hasAccess {
                grantedSection
            } else {
                permissionSection
            }
        }
    }

    private var grantedSection: some View {
        VStack(spacing: 24) {
            Label("Permission Granted", systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)

            shortcutSection

            Button("Restart & Get Started", action: restartAndComplete)
                .buttonStyle(.borderedProminent)
        }
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose your activation shortcut")
                .font(.headline)

            ActivationShortcutRecorder(
                title: "Activation Shortcut",
                selection: Binding(
                    get: { settings.activationModifiers },
                    set: { settings.updateActivationModifiers($0) }
                )
            )

            Text("You can use 1, 2, or 3 modifier keys. Example: ⌥, ⌘ ⌥, or ⌃ ⌥ ⇧.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionSection: some View {
        VStack(spacing: 12) {
            Button("Open System Settings") {
                AccessibilityManager.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)

            Button("Check Again") {
                hasAccess = AccessibilityManager.checkAccess()
            }
            .buttonStyle(.bordered)
        }
    }

    private func restartAndComplete() {
        onComplete()

        // Spawn a shell that waits for this process to exit, then relaunches.
        // NSWorkspace.open() alone won't work: macOS activates the still-running
        // instance instead of creating a new one.
        let bundlePath = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; open \"$0\"", bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}
