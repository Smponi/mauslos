import AppKit
@testable import mouseless
import XCTest

// MARK: - MenuBarPopoverIntegrationTests

/// Opt-in: shows a real `NSPopover` from an offscreen anchor (no activation, no key focus taken).
/// Run: TEST_RUNNER_MOUSELESS_UI_INTEGRATION=1 xcodebuild test ...
/// -only-testing:mouselessTests/MenuBarPopoverIntegrationTests
/// Regression for the old popover: fixed 280×200 content size clipped a 300×273 view, and every state change built
/// a new hosting controller.
@MainActor
final class MenuBarPopoverIntegrationTests: XCTestCase {
    func testPopoverFollowsContentUpdatesInPlaceAndReleasesOnClose() async throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_UI_INTEGRATION"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_MOUSELESS_UI_INTEGRATION=1 to show a real popover")
        }
        let settings = UserSettings.shared
        let originalNotice = settings.activationChangeNoticeRaw
        settings.activationChangeNoticeRaw = ""
        defer { settings.activationChangeNoticeRaw = originalNotice }

        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 40, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 10, y: 10, width: 20, height: 20))
        window.contentView?.addSubview(anchor)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        let model = MouselessStatusModel(runtimeState: .running)
        let controller = MenuBarPopoverController(model: model, actions: MenuBarActions(), activatesApp: false)

        controller.toggle(relativeTo: anchor)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(controller.isShown)
        let hosting = try XCTUnwrap(controller.hostingController)
        let fitting = hosting.view.fittingSize
        XCTAssertEqual(controller.contentSize.width, fitting.width, accuracy: 1, "width follows content")
        XCTAssertEqual(controller.contentSize.height, fitting.height, accuracy: 1, "height follows content")
        let plainHeight = controller.contentSize.height

        settings.activationChangeNoticeRaw = ActivationChangeNotice.movedToRightOption.rawValue
        model.runtimeState = .disabled
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertTrue(controller.hostingController === hosting, "state changes update in place")
        XCTAssertGreaterThan(controller.contentSize.height, plainHeight + 40, "notice card grows the popover")

        controller.close()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertFalse(controller.isShown)
        XCTAssertNil(controller.hostingController, "closed popover keeps no SwiftUI hierarchy")
    }
}
