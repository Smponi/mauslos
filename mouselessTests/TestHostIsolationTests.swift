import AppKit
@testable import mouseless
import XCTest

/// The test host must not behave like an installed Mouseless (ADR 0010): no runtime, no windows, no real settings.
/// `bin/gate` additionally fingerprints the real preferences file around the whole run.
@MainActor
final class TestHostIsolationTests: XCTestCase {
    // MARK: - Internal

    func testLaunchContextIsDetectedFromInjectedTestBundle() {
        XCTAssertEqual(LaunchContext.current, .testHost)
        XCTAssertEqual(LaunchContext(environment: [:]), .application)
        XCTAssertEqual(LaunchContext(environment: ["XCTestConfigurationFilePath": ""]), .application)
        XCTAssertEqual(LaunchContext(environment: ["XCTestBundlePath": "Contents/PlugIns/x.xctest"]), .testHost)
    }

    func testHostStartsNoAppMachinery() {
        XCTAssertFalse(NSApp.delegate is AppDelegate, "AppDelegate would start runtime, event tap and menu bar item")
        XCTAssertFalse(NSApp.windows.contains { $0 is OnboardingWindow }, "Setup guide must not open in the test host")
    }

    func testSettingsUseAPrivateSuite() throws {
        let realDomain = try XCTUnwrap(Bundle.main.bundleIdentifier)
        XCTAssertEqual(realDomain, "com.phil.mouseless")
        XCTAssertFalse(UserDefaults.mouseless === UserDefaults.standard)
        let expectedVersion = touchSettings()
        XCTAssertEqual(
            UserDefaults.mouseless.integer(forKey: SettingsMigration.Key.version),
            expectedVersion,
            "Migration must run on the test suite"
        )

        let key = "testHostIsolationProbe"
        UserDefaults.mouseless.set(true, forKey: key)
        defer { UserDefaults.mouseless.removeObject(forKey: key) }
        XCTAssertNil(UserDefaults.standard.persistentDomain(forName: realDomain)?[key])
    }

    func testSettingsWritesStayInTheTestSuite() throws {
        let settings = UserSettings.shared
        let original = settings.hintLabelScale
        defer { settings.hintLabelScale = original }
        settings.hintLabelScale = 0.6125
        XCTAssertEqual(UserDefaults.mouseless.double(forKey: "hintLabelScale"), 0.6125)
        let realDomain = try XCTUnwrap(Bundle.main.bundleIdentifier)
        XCTAssertNotEqual(
            UserDefaults.standard.persistentDomain(forName: realDomain)?["hintLabelScale"] as? Double,
            0.6125
        )
    }

    func testSuiteNameIsStablePerBuiltHost() {
        let first = UserDefaults.testHostSuiteName(for: "/DerivedData/A/mouseless.app")
        XCTAssertEqual(first, UserDefaults.testHostSuiteName(for: "/DerivedData/A/mouseless.app"))
        XCTAssertNotEqual(first, UserDefaults.testHostSuiteName(for: "/DerivedData/B/mouseless.app"))
        XCTAssertTrue(first.hasPrefix("com.phil.mouseless.testhost."))
    }

    // MARK: - Private

    /// Forces `UserSettings.shared` (and with it the migration) to exist; returns the expected version.
    private func touchSettings() -> Int {
        _ = UserSettings.shared.hintLabelScale
        return SettingsMigration.currentVersion
    }
}
