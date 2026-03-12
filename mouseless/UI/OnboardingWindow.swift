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
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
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

            if hasAccess {
                Label("Permission Granted", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)

                Button("Restart & Get Started") {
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
                .buttonStyle(.borderedProminent)
            } else {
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
        .padding(32)
        .frame(width: 400, height: 300)
    }

    // MARK: - Private

    @State private var hasAccess = AccessibilityManager.checkAccess()
}
