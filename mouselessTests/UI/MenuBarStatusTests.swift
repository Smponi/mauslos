@testable import mouseless
import XCTest

final class MenuBarStatusTests: XCTestCase {
    func testEveryStateHasDistinctSymbolAndText() {
        let states: [MenuBarStatus] = [
            MenuBarStatus(runtimeState: .running, needsPermission: false),
            MenuBarStatus(runtimeState: .disabled, needsPermission: false),
            MenuBarStatus(runtimeState: .disabled, needsPermission: true),
            MenuBarStatus(runtimeState: .failed(.interactionReleaseFailed), needsPermission: false),
        ]

        XCTAssertEqual(Set(states.map(\.badgeSymbolName)).count, states.count, "Status must not rely on color")
        XCTAssertEqual(Set(states.map(\.title)).count, states.count)
        XCTAssertNotEqual(states[0].symbolName, states[1].symbolName, "Menu bar icon differs active vs paused")
    }

    func testRunningOverridesPermissionHint() {
        let status = MenuBarStatus(runtimeState: .running, needsPermission: true)

        XCTAssertEqual(status.kind, .active)
        XCTAssertFalse(status.showsSetupInsteadOfToggle)
    }

    func testTransitionsDisableToggle() {
        XCTAssertFalse(MenuBarStatus(runtimeState: .starting, needsPermission: false).isToggleEnabled)
        XCTAssertFalse(MenuBarStatus(runtimeState: .stopping, needsPermission: false).isToggleEnabled)
        XCTAssertTrue(MenuBarStatus(runtimeState: .disabled, needsPermission: true).showsSetupInsteadOfToggle)
    }

    func testHintsSkipUnboundActionsAndNeverShowPlaceholder() {
        let bound: [MouseAction: String] = [.moveLeft: "Y", .click: "Q", .hintMode: "F", .gridMode: "G"]

        let hints = MenuBarKeyHint.hints { bound[$0] }

        XCTAssertEqual(hints.map(\.keys), ["Y", "Q", "F", "G"])
        XCTAssertFalse(hints.contains { $0.keys.contains("?") })
    }

    func testMovementKeepsOneCapPerKey() {
        let bound: [MouseAction: String] = [.moveLeft: "Y", .moveDown: "U", .moveUp: "I", .moveRight: "O"]

        let movement = MenuBarKeyHint.hints { bound[$0] }.first

        XCTAssertEqual(movement?.keyCaps, ["Y", "U", "I", "O"])
        XCTAssertEqual(movement?.keys, "Y U I O", "joined form stays for the setup guide and VoiceOver")
    }

    func testSwitchPositionPerState() {
        XCTAssertTrue(MenuBarStatus(runtimeState: .running, needsPermission: false).isSwitchOn)
        XCTAssertTrue(MenuBarStatus(runtimeState: .starting, needsPermission: false).isSwitchOn)
        XCTAssertFalse(MenuBarStatus(runtimeState: .stopping, needsPermission: false).isSwitchOn)
        XCTAssertFalse(MenuBarStatus(runtimeState: .disabled, needsPermission: true).isSwitchOn)
        XCTAssertNotEqual(
            MenuBarStatus(runtimeState: .running, needsPermission: false).tone,
            MenuBarStatus(runtimeState: .disabled, needsPermission: false).tone
        )
    }

    func testFreshDefaultsExposePrimaryModesInMenu() {
        let mapping = UserSettings.defaultKeyMapping
        let hints = MenuBarKeyHint.hints { action in
            mapping.filter { $0.value == action }.keys.min().map { String($0) }
        }
        let labels = Set(hints.map(\.label))

        let expected = [
            String(localized: "Hints"), String(localized: "Grid"), String(localized: "Scroll Target"),
            String(localized: "Actions"), String(localized: "Click"), String(localized: "Move"),
        ]
        for label in expected {
            XCTAssertTrue(labels.contains(label), "\(label) missing from menu bar hints")
        }
        XCTAssertFalse(labels.contains(String(localized: "Double Click")), "Unbound by default; must be hidden")
    }
}
