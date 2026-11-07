@testable import mouseless
import Observation
import XCTest

// MARK: - SettingsModelTests

/// Settings window models: search, section model, window state persistence, the observable store facade and the
/// shared status model. Uses the test host's private defaults suite and restores what it changes.
@MainActor
final class SettingsModelTests: XCTestCase {
    // MARK: - Internal

    override func tearDown() async throws {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        for section in [SettingsSection.pointer, .hints, .grid, .scrolling, .keyboard, .clicks] {
            store.restoreDefaults(section)
        }
        try await super.tearDown()
    }

    // MARK: Search

    func testSearchFindsSettingByTitleKeywordAndPage() {
        XCTAssertTrue(SettingsSearch.results(for: SettingID.pointerSpeed.title).contains(.pointerSpeed))
        let keyword = String(SettingID.electron.keywords.split(separator: " ").first ?? "")
        XCTAssertTrue(SettingsSearch.results(for: keyword).contains(.electron))
        let byPage = SettingsSearch.results(for: SettingsSection.grid.title)
        XCTAssertTrue(byPage.contains(.gridRightClick), "page title matches every setting on it")
    }

    func testSearchNeedsEveryWordAndIgnoresCaseAndEmptyQueries() {
        XCTAssertEqual(SettingsSearch.results(for: "   "), [])
        let title = SettingID.scrollSpeed.title
        XCTAssertEqual(SettingsSearch.results(for: title.uppercased()).first, .scrollSpeed)
        XCTAssertEqual(SettingsSearch.results(for: "\(title) zzqx"), [], "all words must match")
    }

    func testSearchResultsFollowSidebarOrder() {
        let results = SettingID.allCases
        let order = results.map { SettingsSection.allCases.firstIndex(of: $0.section) ?? 0 }
        XCTAssertEqual(order, order.sorted(), "SettingID must be declared in sidebar order")
        XCTAssertEqual(
            SettingsSearch.sections(for: [.vimMode, .pointerSpeed]),
            [.pointer, .vim]
        )
    }

    func testEveryPageHasSearchableSettingsAndDistinctTitles() {
        for section in SettingsSection.allCases {
            XCTAssertTrue(SettingID.allCases.contains { $0.section == section }, "\(section) has no settings")
        }
        let titles = SettingID.allCases.map { "\($0.section.rawValue)/\($0.title)" }
        XCTAssertEqual(Set(titles).count, titles.count)
        XCTAssertEqual(Set(SettingsSection.allCases.map(\.title)).count, SettingsSection.allCases.count)
    }

    func testSearchStaysFast() {
        let start = Date()
        for _ in 0..<200 {
            _ = SettingsSearch.results(for: "sc")
        }
        // Per keystroke well under a frame; generous bound for CI machines.
        XCTAssertLessThan(Date().timeIntervalSince(start) / 200, 0.004)
    }

    // MARK: Window state

    func testWindowStateRemembersSectionAndFrame() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SettingsModelTests.windowState"))
        defaults.removePersistentDomain(forName: "SettingsModelTests.windowState")
        let state = SettingsWindowState(defaults: defaults)

        XCTAssertEqual(state.lastSection, .general)
        XCTAssertNil(state.frameDescriptor)

        state.lastSection = .hints
        state.frameDescriptor = "100 100 800 600 0 0 1512 982 "

        let reopened = SettingsWindowState(defaults: defaults)
        XCTAssertEqual(reopened.lastSection, .hints)
        XCTAssertEqual(reopened.frameDescriptor, "100 100 800 600 0 0 1512 982 ")

        defaults.set("removedPage", forKey: "settingsWindowLastSection")
        XCTAssertEqual(reopened.lastSection, .general, "unknown page falls back to General")
    }

    func testNavigationOpensSettingOnItsPage() {
        let navigation = SettingsNavigation(section: .general)
        navigation.open(.scanDepth)
        XCTAssertEqual(navigation.section, .advanced)
        XCTAssertEqual(navigation.focus.target, .scanDepth)
        XCTAssertEqual(navigation.focus.highlighted, .scanDepth)
    }

    // MARK: Store

    func testStoreWritesThrough() {
        let settings = UserSettings.shared
        let store = SettingsStore(settings: settings, launchAtLogin: FakeLaunchAtLogin())

        store.pointerSpeed = 2000
        store.gridRightClickModifier = .command
        store.hintCharacters = "jkl"

        XCTAssertEqual(settings.pointerSpeed, 2000)
        XCTAssertEqual(settings.gridRightClickModifier, .command)
        XCTAssertEqual(settings.hintCharacters, "jkl")
    }

    func testStoreObservesOnlyWhatAViewReads() {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        var pointerReaderInvalidated = false
        withObservationTracking {
            _ = store.pointerSpeed
        } onChange: {
            pointerReaderInvalidated = true
        }

        store.hintLabelScale = store.hintLabelScale == 1 ? 0.9 : 1
        XCTAssertFalse(pointerReaderInvalidated, "a slider elsewhere must not invalidate this view")

        store.pointerSpeed += 100
        XCTAssertTrue(pointerReaderInvalidated)
    }

    func testStoreReloadAssignsOnlyChangedValues() {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        var invalidated = false
        withObservationTracking {
            _ = store.scrollSpeed
        } onChange: {
            invalidated = true
        }

        store.load()

        XCTAssertFalse(invalidated, "re-reading equal values is not a change")
    }

    func testStorePicksUpChangesMadeElsewhere() async {
        let settings = UserSettings.shared
        let store = SettingsStore(settings: settings, launchAtLogin: FakeLaunchAtLogin())

        settings.scrollSpeed = 12
        settings.assignKey(0x07, to: .doubleClick)
        await Task.yield()
        await drainMainQueue()

        XCTAssertEqual(store.scrollSpeed, 12)
        XCTAssertEqual(store.keys(for: .doubleClick), [0x07])
    }

    func testRestoreDefaultsResetsOnlyThatPage() {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        store.pointerSpeed = 2900
        store.pointerAcceleration = false
        store.scrollSpeed = 17

        store.restoreDefaults(.pointer)

        XCTAssertEqual(store.pointerSpeed, PointerSpeed.defaultValue)
        XCTAssertTrue(store.pointerAcceleration)
        XCTAssertEqual(store.scrollSpeed, 17, "other pages keep their values")
    }

    func testRestoreKeysAndClicks() {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        store.assignKey(0x07, to: .doubleClick)
        store.updateClickConfig(
            mode: .normal, keyCode: 0x07, config: ClickActionConfig(mouseButton: .middle, clickType: .single)
        )
        XCTAssertTrue(store.canRestoreDefaults(.keyboard))
        XCTAssertTrue(store.canRestoreDefaults(.clicks))

        store.restoreDefaults(.keyboard)
        store.restoreDefaults(.clicks)

        XCTAssertFalse(store.canRestoreDefaults(.keyboard))
        XCTAssertFalse(store.canRestoreDefaults(.clicks), "fresh default ids must not count as a change")
        XCTAssertEqual(store.keyMapping, UserSettings.defaultKeyMapping)
    }

    func testLaunchAtLoginReflectsTheService() {
        let service = FakeLaunchAtLogin()
        let store = SettingsStore(launchAtLogin: service)
        XCTAssertFalse(store.launchAtLoginEnabled)

        store.launchAtLoginEnabled = true

        XCTAssertTrue(service.isEnabled)
        XCTAssertTrue(store.launchAtLoginEnabled)
    }

    func testRestoreDefaultsNeverTouchesSetupStateOrLogin() {
        let settings = UserSettings.shared
        let service = FakeLaunchAtLogin()
        service.isEnabled = true
        let store = SettingsStore(settings: settings, launchAtLogin: service)
        let onboarding = settings.onboardingCompleted
        let vim = settings.vimModeConfig

        for section in SettingsSection.allCases {
            store.restoreDefaults(section)
        }

        XCTAssertEqual(settings.onboardingCompleted, onboarding)
        XCTAssertEqual(settings.vimModeConfig, vim)
        XCTAssertTrue(service.isEnabled)
    }

    func testRestoredValuesMatchFreshInstallDefaults() {
        let store = SettingsStore(launchAtLogin: FakeLaunchAtLogin())
        store.hintCharacters = "qwer"
        store.hintScanningDepth = 44
        store.activationTapThreshold = 0.3

        for section in SettingsSection.allCases {
            store.restoreDefaults(section)
        }

        XCTAssertEqual(store.hintCharacters, "asdfghjkl")
        XCTAssertEqual(store.hintScanningDepth, 30)
        XCTAssertEqual(store.activationTapThreshold, ActivationGestureDetector.defaultTapThreshold)
        XCTAssertEqual(store.activationModifiers, .default)
    }

    // MARK: Status model

    func testStatusModelSwitchOpensSetupWithoutAccess() {
        let flow = PermissionFlow(isTrusted: { false }, isRuntimeRunning: { false }, startRuntime: { .started })
        let model = MouselessStatusModel(runtimeState: .disabled, permissionFlow: flow)
        var toggles = 0
        var setups = 0
        model.onToggle = { toggles += 1 }
        model.onShowSetup = { setups += 1 }

        model.setEnabled(true)

        XCTAssertEqual(model.status.kind, .needsPermission)
        XCTAssertEqual(toggles, 0)
        XCTAssertEqual(setups, 1)
    }

    func testStatusModelSwitchIgnoresNoOpsAndTransitions() {
        let model = MouselessStatusModel(runtimeState: .running)
        var toggles = 0
        model.onToggle = { toggles += 1 }

        model.setEnabled(true)
        XCTAssertEqual(toggles, 0, "already on")
        model.setEnabled(false)
        XCTAssertEqual(toggles, 1)

        model.runtimeState = .stopping
        model.setEnabled(true)
        XCTAssertEqual(toggles, 1, "no input while a transition runs")
    }

    func testStatusModelUpdatesObserversInPlace() {
        let model = MouselessStatusModel(runtimeState: .disabled)
        var invalidated = false
        withObservationTracking {
            _ = model.status
        } onChange: {
            invalidated = true
        }

        model.runtimeState = .running

        XCTAssertTrue(invalidated)
        XCTAssertTrue(model.status.isSwitchOn)
    }

    func testFailedStopKeepsSwitchOnSoTurningOffRetries() {
        let status = MenuBarStatus(runtimeState: .failed(.interactionReleaseFailed), needsPermission: false)
        XCTAssertTrue(status.isSwitchOn)
        XCTAssertEqual(status.tone, .critical)
    }

    // MARK: Previews

    func testHintPreviewLabelsFollowCharacters() {
        XCTAssertEqual(HintBadgePreview.labels(from: "jkl", count: 3), ["jj", "jk", "jl"])
        XCTAssertEqual(HintBadgePreview.labels(from: "aab", count: 3), ["aa", "ab"], "duplicates count once")
        XCTAssertEqual(HintBadgePreview.labels(from: "", count: 3), [])
    }

    // MARK: - Private

    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}
