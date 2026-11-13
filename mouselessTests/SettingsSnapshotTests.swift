import AppKit
@testable import mouseless
import SwiftUI
import XCTest

// MARK: - SettingsSnapshotTests

/// Opt-in visual check of the menu bar menu's rows (every status, with and without the notice; native items drawn as
/// plain text, the real menu is AppKit's) and every Settings
/// page (sidebar drawn flat, see `makeFlatSettingsSnapshot`), light and dark. Writes PNGs; asserts nothing about
/// pixels. Language follows the test run:
///   TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR=/tmp/shots xcodebuild test -testLanguage de ...
///   -only-testing:mouselessTests/SettingsSnapshotTests
/// Files are named `<lang>/<surface>[-dark].png`.
@MainActor
final class SettingsSnapshotTests: XCTestCase {
    // MARK: - Internal

    func testRenderMenuBarMenu() async throws {
        let output = try outputDirectory()
        let settings = UserSettings.shared
        let originalNotice = settings.activationChangeNoticeRaw
        defer { settings.activationChangeNoticeRaw = originalNotice }

        let states: [(name: String, state: MouselessRuntimeState, flow: PermissionFlow?)] = [
            ("active", .running, nil),
            ("paused", .disabled, nil),
            ("starting", .starting, nil),
            ("needs-permission", .disabled, PermissionFlow(
                isTrusted: { false }, isRuntimeRunning: { false }, startRuntime: { .failed(.eventTapUnavailable) }
            )),
            ("failed", .failed(.interactionReleaseFailed), nil),
        ]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for withNotice in [false, true] {
                settings.activationChangeNoticeRaw = withNotice ? ActivationChangeNotice.movedToRightOption.rawValue : ""
                for item in states where withNotice == false || item.name == "active" {
                    let model = MouselessStatusModel(runtimeState: item.state, permissionFlow: item.flow)
                    try await render(
                        MenuBarMenuSnapshot(model: model, settings: settings),
                        appearance: appearance,
                        to: output, name: "menubar-\(item.name)\(withNotice ? "-notice" : "")"
                    )
                }
            }
        }
    }

    func testRenderEverySettingsPage() async throws {
        let output = try outputDirectory()
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for section in SettingsSection.allCases {
                let (content, _) = makeFlatSettingsSnapshot(section: section)
                try await render(
                    content,
                    size: CGSize(width: 780, height: section == .keyboard ? 1180 : 760),
                    appearance: appearance,
                    to: output,
                    name: "settings-\(String(format: "%02d", section.index))-\(section.rawValue)"
                )
            }
        }
    }

    func testRenderSearch() async throws {
        let output = try outputDirectory()
        let (content, navigation) = makeFlatSettingsSnapshot(section: .pointer)
        navigation.searchText = String(SettingID.pointerSpeed.keywords.split(separator: " ").first ?? "cursor")
        try await render(
            content, size: CGSize(width: 780, height: 560), appearance: .aqua, to: output, name: "settings-search"
        )
    }

    // MARK: - Private

    private func outputDirectory() throws -> URL {
        guard let directory = ProcessInfo.processInfo.environment["MOUSELESS_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR to render settings snapshots")
        }
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let output = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(language)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        return output
    }

    /// Popovers size themselves: render at the view's fitting size.
    private func render(
        _ view: some View,
        size: CGSize? = nil,
        appearance: NSAppearance.Name,
        to directory: URL,
        name: String
    )
        async throws {
        let probe = NSHostingView(rootView: view)
        let fitted = size ?? probe.fittingSize
        let (window, hosting) = OffscreenRenderer.host(
            view.background(.background),
            size: fitted,
            appearance: appearance
        )
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        let data = try OffscreenRenderer.png(hosting)
        let suffix = appearance == .darkAqua ? "-dark" : ""
        try data.write(to: directory.appendingPathComponent("\(name)\(suffix).png"))
    }
}

extension SettingsSection {
    fileprivate var index: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }
}

// MARK: - MenuBarMenuSnapshot

/// The menu's entries stacked like the real menu: SwiftUI rows as they are, native items as text.
private struct MenuBarMenuSnapshot: View {
    // MARK: - Internal

    let model: MouselessStatusModel
    let settings: UserSettings

    var body: some View {
        let entries = MenuBarMenuEntry.entries(
            status: model.status,
            notice: settings.pendingActivationChangeNotice,
            activation: settings.activationModifiers
        )
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                row(entry)
            }
        }
        .padding(.vertical, 6)
        .background(.background)
    }

    // MARK: - Private

    @ViewBuilder
    private func row(_ entry: MenuBarMenuEntry) -> some View {
        switch entry {
        case .header:
            MenuBarHeaderView(model: model)
        case let .note(note):
            MenuBarNoteView(note: note)
        case .shortcuts:
            MenuBarShortcutsView()
        case let .command(title, _, keyEquivalent, isEnabled):
            HStack {
                Text(title)
                Spacer()
                if !keyEquivalent.isEmpty {
                    Text("⌘" + keyEquivalent.uppercased()).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(isEnabled ? .primary : .secondary)
            .padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
            .frame(width: MenuBarMenuMetrics.contentWidth)
        case let .placeholder(text):
            MenuBarPlaceholderView(text: text)
        case .separator:
            Divider().padding(.horizontal, MenuBarMenuMetrics.horizontalInset)
        }
    }
}
