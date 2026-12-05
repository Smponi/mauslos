import AppKit
@testable import mouseless
import SwiftUI
import XCTest

// MARK: - OnboardingSnapshotTests

/// Opt-in visual check of every setup step. Writes PNGs; asserts nothing about pixels.
/// Run: TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR=/tmp/shots xcodebuild test ...
/// -only-testing:mouselessTests/OnboardingSnapshotTests
@MainActor
final class OnboardingSnapshotTests: XCTestCase {
    // MARK: - Internal

    func testRenderEveryStep() async throws {
        guard let directory = ProcessInfo.processInfo.environment["MOUSELESS_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set MOUSELESS_SNAPSHOT_DIR to render onboarding snapshots")
        }
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let cases: [(name: String, step: OnboardingStep, flow: FlowFixture, outcome: PracticeOutcome)] = [
            ("1-welcome", .welcome, .untrusted, .waiting),
            ("2a-permission-waiting", .permission, .untrusted, .waiting),
            ("2b-permission-granted", .permission, .running, .waiting),
            ("2c-permission-tap-failed", .permission, .tapFailed, .waiting),
            ("3-shortcut", .shortcut, .running, .waiting),
            ("4a-practice", .practice, .running, .waiting),
            ("4b-practice-mouse", .practice, .running, .mouseClick),
            ("4c-practice-success", .practice, .running, .success),
            ("5-done", .done, .running, .waiting),
        ]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for item in cases {
                let flow = await item.flow.make()
                let model = OnboardingModel(step: item.step)
                model.practiceOutcome = item.outcome
                let suffix = appearance == .darkAqua ? "-dark" : ""
                try await render(
                    OnboardingView(model: model, permissionFlow: flow) {},
                    appearance: appearance,
                    to: output.appendingPathComponent("\(item.name)\(suffix).png")
                )
            }
        }
    }

    // MARK: - Private

    private func render(_ view: some View, appearance: NSAppearance.Name, to url: URL) async throws {
        let size = OnboardingWindow.contentSize
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -4000, y: -4000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: view)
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

// MARK: - FlowFixture

private enum FlowFixture {
    case untrusted
    case running
    case tapFailed

    // MARK: - Internal

    @MainActor
    func make() async -> PermissionFlow {
        let flow =
            switch self {
            case .untrusted:
                PermissionFlow(isTrusted: { false }, isRuntimeRunning: { false }, startRuntime: { .started })
            case .running:
                PermissionFlow(isTrusted: { true }, isRuntimeRunning: { true }, startRuntime: { .alreadyRunning })
            case .tapFailed:
                PermissionFlow(
                    isTrusted: { true },
                    isRuntimeRunning: { false },
                    startRuntime: { .failed(.eventTapUnavailable) },
                    tapFailureThreshold: 1
                )
            }
        await flow.refresh()
        return flow
    }
}
