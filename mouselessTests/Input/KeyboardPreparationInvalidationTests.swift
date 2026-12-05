import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - KeyboardPreparationInvalidationTests

/// Passed key-downs revoke hint preparation through the event tap, coalesced with mouse input into one burst
/// (replaces the per-key `NSEvent` monitors). Consumed keys never revoke: a hint letter must not cancel its own
/// interaction. Decisions run on the "tap thread" (direct `router.route` calls); main runs when the test says so.
@MainActor
final class KeyboardPreparationInvalidationTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        fixture = KeyFixture()
    }

    func testPassedKeyDownsRevokePreparationOncePerBurst() {
        for keyCode in UInt16(0)..<20 where keyCode != Key.f && keyCode != Key.j {
            XCTAssertEqual(fixture.key(keyCode), .passThrough)
            XCTAssertEqual(fixture.key(keyCode, isAutorepeat: true), .passThrough)
        }
        XCTAssertEqual(fixture.scheduler.pendingCount, 1, "one main hop for the whole burst")
        fixture.runMain()
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1, "one burst, one revocation")

        // The quiet timer closes the burst; the next passed key revokes again.
        XCTAssertTrue(fixture.activity.settleIfQuiet(quietPeriod: 0, at: .max))
        fixture.key(Key.a)
        fixture.runMain()
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 2)
    }

    func testCommandLayerKeysKeyUpsAndFlagsNeverRevoke() {
        fixture.press(Flags.rightOption)
        XCTAssertEqual(fixture.key(Key.j, flags: Flags.rightOption), .consume, "bound key")
        XCTAssertEqual(fixture.key(Key.j, flags: Flags.rightOption, isAutorepeat: true), .consume)
        fixture.press([])
        XCTAssertEqual(fixture.key(Key.j, isAutorepeat: true), .consume, "auto-repeat of a consumed key")
        XCTAssertEqual(fixture.key(Key.j, kind: .keyUp), .consume)
        XCTAssertEqual(fixture.key(Key.a, kind: .keyUp), .passThrough, "key-up passes but never counts")
        XCTAssertEqual(fixture.press(.maskShift), .passThrough, "flagsChanged passes but never counts")
        fixture.runMain()

        XCTAssertEqual(fixture.activity.lastActivity, 0, "nothing recorded")
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0)
        fixture.manager.stopMotion()
    }

    func testHintModeKeysNeverRevokeTheirOwnInteraction() {
        fixture.press(Flags.rightOption)
        fixture.key(Key.f, flags: Flags.rightOption)
        fixture.key(Key.f, kind: .keyUp, flags: Flags.rightOption)
        fixture.press([])
        fixture.runMain()
        XCTAssertEqual(fixture.manager.mode, .hint)

        for character in ["a", "s", "d"] as [Character] {
            XCTAssertEqual(fixture.key(Key.a, character: character), .consume)
            XCTAssertEqual(fixture.key(Key.a, kind: .keyUp), .consume)
        }
        fixture.runMain()

        XCTAssertEqual(fixture.activity.lastActivity, 0)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0)
        XCTAssertEqual(fixture.hint.handleCharCalledWith, ["a", "s", "d"])
    }

    func testStoppedRouterRecordsNothing() {
        fixture.manager.isRunning = false
        XCTAssertEqual(fixture.key(Key.a), .passThrough)
        fixture.runMain()
        XCTAssertEqual(fixture.activity.lastActivity, 0)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0)
    }

    func testMouseAndKeyboardShareOneBurst() {
        fixture.manager.router.noteMouse(MouseInput(isSynthetic: false))
        fixture.key(Key.a)
        fixture.key(Key.s)
        fixture.manager.router.noteMouse(MouseInput(kind: .scroll, isSynthetic: false))
        fixture.runMain()
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1)
    }

    func testRevocationIsQueuedInDecisionOrder() {
        fixture.key(Key.a)
        fixture.press(Flags.rightOption)
        fixture.key(Key.j, flags: Flags.rightOption)
        var batch: [StampedEffect] = []
        fixture.manager.router.effects.take(into: &batch)
        XCTAssertEqual(batch.first?.effect, .invalidatePreparation, "the passed key's effect precedes later ones")
        XCTAssertEqual(batch.count { $0.effect == .invalidatePreparation }, 1)
    }

    // MARK: - Private

    private var fixture = KeyFixture()
}

// MARK: - Tap callback and main-hosted path

extension KeyboardPreparationInvalidationTests {
    func testTapCallbackRevokesForPassedKeyDownOnly() throws {
        let host = HostFixture()
        host.settings.keyMapping = [Key.j: .moveUp]
        XCTAssertTrue(host.manager.start())
        defer { host.manager.stop(reason: .appDisabled) }
        let keyboard = try XCTUnwrap(host.factory.keyboardCallback)
        let keyUp = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: Key.a, keyDown: false))
        let keyDown = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: Key.a, keyDown: true))

        XCTAssertNotNil(keyboard(host.proxy, .keyUp, keyUp, host.factory.refcon))
        host.manager.drainInputEffects()
        XCTAssertEqual(host.hint.invalidatePreparationCallCount, 0)

        XCTAssertNotNil(keyboard(host.proxy, .keyDown, keyDown, host.factory.refcon), "the app gets its key")
        XCTAssertNotNil(keyboard(host.proxy, .keyDown, keyDown, host.factory.refcon))
        host.manager.drainInputEffects()
        XCTAssertEqual(host.hint.invalidatePreparationCallCount, 1)
    }

    func testMainHostedPathCountsPassedKeysButNotVIMConsumedOnes() throws {
        let settings = MockSettings()
        settings.vimModeConfig.enabled = true
        let hint = MockHintController()
        let vim = MockVIMModeController()
        let manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: hint,
            gridController: MockGridController(),
            vimController: vim,
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController(),
            frameDriver: ManualFrameDriver()
        )
        manager.isRunning = true
        let keyDown = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: Key.a, keyDown: true))

        vim.handleKeyEventReturnValue = .consumed
        XCTAssertNil(manager.handleEvent(type: .keyDown, event: keyDown), "VIM consumed the key")
        XCTAssertEqual(manager.router.preparationActivity.lastActivity, 0)
        XCTAssertEqual(hint.invalidatePreparationCallCount, 0)

        vim.handleKeyEventReturnValue = .passThrough
        XCTAssertNotNil(manager.handleEvent(type: .keyDown, event: keyDown))
        XCTAssertNotNil(manager.handleEvent(type: .keyDown, event: keyDown))
        XCTAssertEqual(hint.invalidatePreparationCallCount, 1, "passed: one revocation per burst")
        manager.isRunning = false
    }

    func testTurningHintModeOnRevokesPreparationOnce() async {
        let host = HostFixture()
        XCTAssertTrue(host.manager.start())
        defer { host.manager.stop(reason: .appDisabled) }
        host.settings.hintModeEnabled = false
        await settingsWritten(host)
        XCTAssertEqual(host.hint.invalidatePreparationCallCount, 0, "turning it off needs nothing")

        // Bursts opened while it was off have no quiet timer behind them; enabling starts a preparation itself.
        host.settings.hintModeEnabled = true
        await settingsWritten(host)
        XCTAssertEqual(host.hint.invalidatePreparationCallCount, 1)
        await settingsWritten(host)
        XCTAssertEqual(host.hint.invalidatePreparationCallCount, 1, "only the off → on edge")
    }

    // MARK: - Private

    /// Posts the defaults-change notification the manager observes and lets main run the refresh it schedules
    /// (observer block, then one `DispatchQueue.main.async` hop): FIFO round trips, no timing.
    private func settingsWritten(_ host: HostFixture) async {
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: host.manager.settingsStore)
        for _ in 0..<3 {
            let turn = expectation(description: "main turn")
            DispatchQueue.main.async { turn.fulfill() }
            await fulfillment(of: [turn], timeout: 5)
        }
    }
}

// MARK: - Mode entry and the input burst

extension KeyboardPreparationInvalidationTests {
    func testModeEntryEndsTheInputBurstAtTheRouterDecision() {
        fixture.mouse(at: 100)
        fixture.press(Flags.rightOption)
        XCTAssertEqual(fixture.key(Key.f, flags: Flags.rightOption, timestamp: 1000), .consume, "enters Hint")
        // Main has not paused preparation yet; the click after the entry must still revoke (it cancels the hints).
        fixture.mouse(at: 1200)
        fixture.runMain()

        XCTAssertEqual(fixture.hint.activateCallCount, 1)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 2, "the burst before, and the click after")
    }

    func testMouseEventOlderThanTheModeEntryNeverRevokes() {
        fixture.press(Flags.rightOption)
        fixture.key(Key.f, flags: Flags.rightOption, timestamp: 1000)
        fixture.mouse(at: 900)
        fixture.runMain()
        XCTAssertEqual(fixture.activity.lastActivity, 0, "delivered late, happened before the interaction")
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0)

        fixture.mouse(at: 1100)
        fixture.runMain()
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1)
    }

    func testMouseEventBeforeTheActivationTapPressKeepsTapHints() {
        fixture.press(Flags.rightOption, timestamp: 100)
        fixture.now += 0.05
        fixture.press([], timestamp: 200)
        XCTAssertEqual(fixture.manager.router.read(\.mode), .hint)

        fixture.mouse(at: 50)
        fixture.runMain()

        XCTAssertEqual(fixture.manager.mode, .hint)
        XCTAssertEqual(fixture.hint.deactivateCallCount, 0)
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 0)
    }
}

// MARK: - KeyFixture

@MainActor
private final class KeyFixture {
    // MARK: - Lifecycle

    init() {
        let clock = LockedValue<CFTimeInterval>(10)
        self.clock = clock
        settings.keyMapping = [Key.f: .hintMode, Key.j: .moveUp]
        manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: hint,
            gridController: MockGridController(),
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController(),
            frameDriver: ManualFrameDriver(),
            clock: { clock.value },
            isSecureInputEnabled: { false },
            effectScheduler: scheduler
        )
        manager.isRunning = true
    }

    // MARK: - Internal

    let settings = MockSettings()
    let hint = MockHintController()
    let scheduler = ManualEffectScheduler()
    let manager: EventTapManager

    var activity: PreparationActivity {
        manager.router.preparationActivity
    }

    var now: CFTimeInterval {
        get { clock.value }
        set { clock.value = newValue }
    }

    @discardableResult
    func press(_ flags: CGEventFlags, timestamp: UInt64 = 0) -> RoutingDecision {
        manager.router.route(KeyInput(kind: .flagsChanged, keyCode: 0x3D, flags: flags, timestamp: timestamp))
    }

    func mouse(at timestamp: UInt64) {
        manager.router.noteMouse(MouseInput(isSynthetic: false, timestamp: timestamp))
    }

    @discardableResult
    func key(
        _ keyCode: UInt16,
        kind: KeyInput.Kind = .keyDown,
        flags: CGEventFlags = [],
        isAutorepeat: Bool = false,
        character: Character? = nil,
        timestamp: UInt64 = 0
    )
        -> RoutingDecision {
        manager.router.route(KeyInput(
            kind: kind, keyCode: keyCode, flags: flags, isAutorepeat: isAutorepeat, character: character,
            timestamp: timestamp
        ))
    }

    func runMain() {
        scheduler.runAll()
    }

    // MARK: - Private

    private let clock: LockedValue<CFTimeInterval>
}

// MARK: - Key

private enum Key {
    static let a: UInt16 = 0x00
    static let s: UInt16 = 0x01
    static let f: UInt16 = 0x03
    static let j: UInt16 = 0x26
}

// MARK: - Flags

private enum Flags {
    static let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
}
