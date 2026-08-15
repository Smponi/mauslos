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
        let store = InMemoryVIMModeConfigStore(data: try JSONEncoder().encode(optedIn))

        let settings = UserSettings(vimModeConfigStore: store)

        XCTAssertTrue(settings.vimModeEnabled)
        XCTAssertEqual(settings.vimModeConfig, optedIn)
    }
}

// MARK: - InMemoryVIMModeConfigStore

private final class InMemoryVIMModeConfigStore: VIMModeConfigStoring {
    init(data: Data? = nil) {
        self.data = data
    }

    var data: Data?

    func load() -> Data? {
        data
    }

    func save(_ data: Data) {
        self.data = data
    }
}
