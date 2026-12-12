@testable import mauslos
import XCTest

// MARK: - AppUpdaterTests

/// Updates exist only in builds with a feed and a key (ADR 0014); the menu offers the check only then.
final class AppUpdaterTests: XCTestCase {
    // MARK: - Internal

    func testConfiguredOnlyWithHTTPSFeedAndKey() {
        let feed = "https://github.com/Smponi/mauslos/releases/latest/download/appcast.xml"
        let key = "pfIShU4dEXqPd5ObYNfDBiQWcXozk7estwzTnF9BamQ="

        XCTAssertTrue(SparkleAppUpdater.isConfigured(info: ["SUFeedURL": feed, "SUPublicEDKey": key]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: ["SUFeedURL": feed, "SUPublicEDKey": ""]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: ["SUFeedURL": feed]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: ["SUFeedURL": "", "SUPublicEDKey": key]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: [
            "SUFeedURL": "http://example.com/appcast.xml",
            "SUPublicEDKey": key,
        ]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: [
            "SUFeedURL": feed,
            "SUPublicEDKey": "$(SPARKLE_PUBLIC_ED_KEY)",
        ]))
        XCTAssertFalse(SparkleAppUpdater.isConfigured(info: [:]))
    }

    func testMenuHidesUpdateCheckWithoutUpdater() {
        let entries = entries(updates: .unavailable)

        XCTAssertFalse(entries.contains { $0.command == .checkForUpdates })
    }

    func testMenuOffersUpdateCheckAfterSetupGuide() {
        let commands = entries(updates: .available(isEnabled: true)).compactMap(\.command)

        XCTAssertEqual(commands, [.toggle, .openSettings, .showSetup, .checkForUpdates, .quit])
    }

    func testUpdateCheckDisabledWhileOneRuns() {
        let item = entries(updates: .available(isEnabled: false)).first { $0.command == .checkForUpdates }

        XCTAssertEqual(
            item,
            .command(title: String(localized: "Check for Updates…"), command: .checkForUpdates, isEnabled: false)
        )
    }

    func testMenuCommandRunsUpdaterCheck() {
        let updater = FakeUpdater()
        let model = MauslosStatusModel(runtimeState: .running)
        model.updater = updater
        let controller = MenuBarMenuController(model: model, actions: MenuBarActions())

        controller.perform(.checkForUpdates)

        XCTAssertEqual(updater.checks, 1)
    }

    // MARK: - Private

    private func entries(updates: UpdateMenuState) -> [MenuBarMenuEntry] {
        MenuBarMenuEntry.entries(
            status: MenuBarStatus(runtimeState: .running, needsPermission: false),
            notice: nil,
            activation: .default,
            updates: updates
        )
    }
}

// MARK: - FakeUpdater

private final class FakeUpdater: AppUpdating {
    var canCheckForUpdates = true
    var automaticallyChecksForUpdates = false
    private(set) var checks = 0

    func checkForUpdates() {
        checks += 1
    }
}
