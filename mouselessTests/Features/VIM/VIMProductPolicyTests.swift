@testable import mouseless
import XCTest

// MARK: - VIMProductPolicyTests

@MainActor
final class VIMProductPolicyTests: XCTestCase {
    func testFreshSettingsKeepExperimentalVIMDisabled() {
        let store = InMemoryVIMModeConfigStore()

        let settings = UserSettings(vimModeConfigStore: store)

        XCTAssertFalse(settings.vimModeEnabled)
        XCTAssertFalse(settings.vimModeConfig.enabled)
    }

    func testStoredExplicitVIMOptInRemainsEnabled() throws {
        var optedIn = VIMModeConfig.default
        optedIn.enabled = true
        let store = try InMemoryVIMModeConfigStore(data: JSONEncoder().encode(optedIn))

        let settings = UserSettings(vimModeConfigStore: store)

        XCTAssertTrue(settings.vimModeEnabled)
        XCTAssertEqual(settings.vimModeConfig, optedIn)
    }

    func testExperimentalWarningCopyNamesStatusRiskAndV2Plan() {
        XCTAssertEqual(VIMExperimentalPolicy.badge, "Experimental")
        XCTAssertEqual(VIMExperimentalPolicy.title, "Not production-ready")
        XCTAssertEqual(VIMExperimentalPolicy.optInLabel, "Enable Experimental VIM Mode")
        XCTAssertTrue(VIMExperimentalPolicy.warning.contains("unexpected behavior"))
        XCTAssertTrue(VIMExperimentalPolicy.warning.contains("duplicated actions"))
        XCTAssertTrue(VIMExperimentalPolicy.warning.contains("planned for V2"))
    }
}

// MARK: - InMemoryVIMModeConfigStore

private final class InMemoryVIMModeConfigStore: VIMModeConfigStoring {
    // MARK: - Lifecycle

    init(data: Data? = nil) {
        self.data = data
    }

    // MARK: - Internal

    var data: Data?

    func load() -> Data? {
        data
    }

    func save(_ data: Data) {
        self.data = data
    }
}
