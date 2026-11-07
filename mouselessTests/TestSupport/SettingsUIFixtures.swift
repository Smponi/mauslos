import AppKit
@testable import mouseless
import SwiftUI
import XCTest

// MARK: - FakeLaunchAtLogin

/// Never touches `SMAppService`.
final class FakeLaunchAtLogin: LaunchAtLoginControlling {
    var isEnabled = false

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }
}

// MARK: - OffscreenRenderer

/// Hosts a view in a borderless window far off screen and renders it once on the CPU. No key window, no focus.
@MainActor
enum OffscreenRenderer {
    static func host(_ view: some View, size: CGSize, appearance: NSAppearance.Name? = nil) -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -4000, y: -4000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        if let appearance {
            window.appearance = NSAppearance(named: appearance)
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        return (window, hosting)
    }

    static func render(_ hosting: NSView) {
        hosting.layoutSubtreeIfNeeded()
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }
    }

    static func png(_ hosting: NSView) throws -> Data {
        hosting.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}

// MARK: - Settings window content

@MainActor
func makeSettingsContent(
    section: SettingsSection,
    state: MouselessRuntimeState? = .running
)
    -> (SettingsWindowContent, SettingsNavigation, SettingsStore) {
    let navigation = SettingsNavigation(section: section)
    let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
    let content = SettingsWindowContent(
        navigation: navigation,
        store: store,
        statusModel: state.map { MouselessStatusModel(runtimeState: $0) }
    )
    return (content, navigation, store)
}

// MARK: - Flat settings layout

/// Sidebar + page side by side without `NavigationSplitView`: offscreen rendering (`cacheDisplay`) cannot capture the
/// split view's glass sidebar, so snapshots draw the same views flat. Not the real window chrome.
@MainActor
func makeFlatSettingsSnapshot(section: SettingsSection) -> (some View, SettingsNavigation) {
    let navigation = SettingsNavigation(section: section)
    let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
    let view = HStack(spacing: 0) {
        SettingsSidebar(navigation: navigation)
            .frame(width: 220)
            .background(.background.secondary)
        Divider()
        SettingsDetail(section: section, statusModel: MouselessStatusModel(runtimeState: .running))
    }
    .environment(store)
    .environment(navigation.focus)
    return (view, navigation)
}
