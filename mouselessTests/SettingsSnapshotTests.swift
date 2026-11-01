import AppKit
@testable import mouseless
import SwiftUI
import XCTest

// MARK: - SettingsSnapshotTests

/// Opt-in visual check of the activation settings, key bindings and menu bar popover. Writes PNGs; asserts nothing
/// about pixels. Renders the current `UserSettings.shared`.
/// Run: TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR=/tmp/shots xcodebuild test ...
/// -only-testing:mouselessTests/SettingsSnapshotTests
@MainActor
final class SettingsSnapshotTests: XCTestCase {
    // MARK: - Internal

    func testRenderActivationSurfaces() async throws {
        guard let directory = ProcessInfo.processInfo.environment["MOUSELESS_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set MOUSELESS_SNAPSHOT_DIR to render settings snapshots")
        }
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .darkAqua ? "-dark" : ""
            try await render(
                Form { ActivationSettingsSection() }.formStyle(.grouped),
                size: CGSize(width: 600, height: 620),
                appearance: appearance,
                to: output.appendingPathComponent("settings-activation\(suffix).png")
            )
            try await render(
                KeybindingsSettingsView(),
                size: CGSize(width: 600, height: 900),
                appearance: appearance,
                to: output.appendingPathComponent("settings-keybindings\(suffix).png")
            )
            try await render(
                MenuBarView(
                    status: MenuBarStatus(runtimeState: .running, needsPermission: false),
                    onToggle: {},
                    onShowSetup: {},
                    onQuit: {}
                ),
                size: CGSize(width: 300, height: 420),
                appearance: appearance,
                to: output.appendingPathComponent("menubar\(suffix).png")
            )
        }
    }

    // MARK: - Private

    private func render(
        _ view: some View,
        size: CGSize,
        appearance: NSAppearance.Name,
        to url: URL
    )
        async throws {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -4000, y: -4000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: view.background(.background))
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        hosting.layoutSubtreeIfNeeded()

        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
}
