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
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 620),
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
        .frame(width: 620, height: 620)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccess()
        }
    }

    // MARK: - Private

    @State private var hasAccess = AccessibilityManager.checkAccess()
    @State private var checkMessage: String?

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
        VStack(spacing: 18) {
            if AccessibilityManager.isRunningFromAppTranslocation || !AccessibilityManager.isRunningFromApplications {
                installLocationWarning
            }

            draggableAppSection

            HStack(spacing: 12) {
                Button("Open System Settings") {
                    AccessibilityManager.openAccessibilitySettings()
                }
                .buttonStyle(.borderedProminent)

                Button("Reveal App") {
                    AccessibilityManager.revealAppInFinder()
                }
                .buttonStyle(.bordered)
            }

            Button("Check Again") {
                refreshAccess()
            }
            .buttonStyle(.bordered)

            if let checkMessage {
                Text(checkMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var installLocationWarning: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Move Mouseless to Applications first")
                    .font(.headline)
                Text(
                    "Downloaded apps can run from a temporary location. Grant permission to the app in " +
                        "/Applications, then relaunch it."
                )
                .font(.caption)
                .foregroundColor(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var draggableAppSection: some View {
        VStack(spacing: 10) {
            Text("Drag Mouseless into the Accessibility list")
                .font(.headline)

            DraggableAppTile(fileURL: AccessibilityManager.appBundleURL)

            Text("System Settings → Privacy & Security → Accessibility")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func refreshAccess() {
        hasAccess = AccessibilityManager.checkAccess()
        checkMessage = hasAccess
            ? "Permission granted. Restart Mouseless to use the new permission."
            : "Still not trusted. Make sure the app you added is the same copy you launched."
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

// MARK: - DraggableAppTile

private struct DraggableAppTile: View {
    let fileURL: URL

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                .resizable()
                .frame(width: 56, height: 56)

            Text("mouseless.app")
                .font(.headline)

            Text("Drag this tile")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(width: 180, height: 130)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(.secondary.opacity(0.25), lineWidth: 1)
        )
        .onDrag {
            NSItemProvider(contentsOf: fileURL) ?? NSItemProvider(object: fileURL.path as NSString)
        }
    }
}
