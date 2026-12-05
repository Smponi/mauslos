import AppKit
@testable import mouseless
import XCTest

// MARK: - MenuBarMenuControllerTests

/// The status item shows a real `NSMenu` (ADR 0012): native items act, SwiftUI rows only display, nothing stays alive
/// after close. Hermetic: the menu is never shown; delegate callbacks are driven directly.
@MainActor
final class MenuBarMenuControllerTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        originalNotice = UserSettings.shared.activationChangeNoticeRaw
        UserSettings.shared.activationChangeNoticeRaw = ""
    }

    override func tearDown() {
        UserSettings.shared.activationChangeNoticeRaw = originalNotice
        super.tearDown()
    }

    func testBuildsNativeCommandsAndDisplayOnlyViews() throws {
        let (controller, _) = makeController(state: .running)

        controller.menuNeedsUpdate(controller.menu)

        let items = controller.menu.items
        XCTAssertEqual(items.count, controller.entries.count)
        let header = try XCTUnwrap(items.first)
        XCTAssertNotNil(header.view, "header is a SwiftUI row")
        XCTAssertFalse(header.isEnabled, "display rows are skipped by keyboard navigation")
        XCTAssertGreaterThan(header.view?.frame.height ?? 0, 20)
        XCTAssertEqual(header.view?.frame.width ?? 0, MenuBarMenuMetrics.contentWidth, accuracy: 1)

        let toggle = items[1]
        XCTAssertNil(toggle.view, "commands are native items")
        XCTAssertEqual(toggle.title, String(localized: "Pause Mouseless"))
        XCTAssertTrue(toggle.isEnabled)

        let settings = try XCTUnwrap(items.first { $0.tag == MenuBarCommand.openSettings.rawValue })
        XCTAssertEqual(settings.keyEquivalent, ",")
        XCTAssertEqual(settings.keyEquivalentModifierMask, .command)
        XCTAssertEqual(items.last?.keyEquivalent, "q")
        XCTAssertFalse(controller.menu.autoenablesItems)
    }

    func testChoosingItemsRunsTheirCommands() throws {
        let (controller, log) = makeController(state: .running)
        controller.menuNeedsUpdate(controller.menu)

        for command in [MenuBarCommand.toggle, .openSettings, .showSetup, .quit] {
            let index = try XCTUnwrap(controller.menu.items.firstIndex { $0.tag == command.rawValue })
            controller.menu.performActionForItem(at: index)
        }

        XCTAssertEqual(log.calls, ["toggle", "settings", "setup", "quit"])
    }

    func testNoticeCommandsDismissTheNotice() throws {
        UserSettings.shared.activationChangeNoticeRaw = ActivationChangeNotice.movedToRightOption.rawValue
        let (controller, log) = makeController(state: .running)
        controller.menuNeedsUpdate(controller.menu)

        let index = try XCTUnwrap(controller.menu.items.firstIndex {
            $0.tag == MenuBarCommand.changeActivation.rawValue
        })
        controller.menu.performActionForItem(at: index)

        XCTAssertNil(UserSettings.shared.pendingActivationChangeNotice)
        XCTAssertEqual(log.calls, ["settings"])
    }

    func testStatusChangeWhileOpenUpdatesItemsInPlace() async throws {
        let (controller, _, model) = makeControllerAndModel(state: .running)
        controller.menuNeedsUpdate(controller.menu)
        controller.menuWillOpen(controller.menu)

        model.runtimeState = .stopping
        try await waitUntil { controller.menu.items[1].title == String(localized: "Pausing…") }

        XCTAssertFalse(controller.menu.items[1].isEnabled, "no toggling during a transition")
        controller.menuDidClose(controller.menu)
    }

    func testUnchangedStateKeepsItems() {
        let (controller, _) = makeController(state: .running)
        controller.menuNeedsUpdate(controller.menu)
        let header = controller.menu.items.first

        controller.menuNeedsUpdate(controller.menu)

        XCTAssertTrue(controller.menu.items.first === header, "no rebuild without a change")
    }

    func testClosedMenuReleasesItems() async throws {
        let (controller, _) = makeController(state: .running)
        controller.menuNeedsUpdate(controller.menu)
        controller.menuWillOpen(controller.menu)

        controller.menuDidClose(controller.menu)
        XCTAssertFalse(controller.menu.items.isEmpty, "items survive until the chosen action has run")
        try await waitUntil { controller.menu.items.isEmpty }

        XCTAssertFalse(controller.isOpen)
        XCTAssertTrue(controller.entries.isEmpty)
    }

    // MARK: - Private

    private final class CallLog {
        var calls: [String] = []
    }

    private var originalNotice = ""

    private func makeController(state: MouselessRuntimeState) -> (MenuBarMenuController, CallLog) {
        let (controller, log, _) = makeControllerAndModel(state: state)
        return (controller, log)
    }

    private func makeControllerAndModel(
        state: MouselessRuntimeState
    )
        -> (MenuBarMenuController, CallLog, MouselessStatusModel) {
        let log = CallLog()
        let model = MouselessStatusModel(runtimeState: state)
        model.onToggle = { log.calls.append("toggle") }
        let controller = MenuBarMenuController(
            model: model,
            actions: MenuBarActions(
                openSettings: { log.calls.append("settings") },
                showSetup: { log.calls.append("setup") },
                grantAccess: { log.calls.append("grant") },
                quit: { log.calls.append("quit") }
            )
        )
        return (controller, log, model)
    }
}
