import CoreGraphics
@testable import mouseless
import Synchronization
import XCTest

// MARK: - InputPipelineRaceTests

/// Router decides on the "tap thread" (here: direct `router.route` calls), main applies effects only when the test
/// runs the manual scheduler — a main thread that is late by as much as the test wants (ADR 0011).
@MainActor
final class InputPipelineRaceTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        fixture = RaceFixture()
    }

    func testKeysTypedBeforeMainEntersHintModeReachTheHintFilterInOrder() {
        fixture.press(Flags.rightOption)
        XCTAssertEqual(fixture.key(Key.f, flags: Flags.rightOption), .consume)
        XCTAssertEqual(fixture.key(Key.a, flags: Flags.rightOption, character: "a"), .consume, "router is in hint")
        XCTAssertEqual(fixture.key(Key.s, flags: Flags.rightOption, character: "s"), .consume)
        XCTAssertEqual(fixture.hint.activateCallCount, 0, "main has not run yet")
        XCTAssertEqual(fixture.scheduler.pendingCount, 1, "one hop for the whole burst")

        fixture.runMain()

        XCTAssertEqual(fixture.manager.mode, .hint)
        XCTAssertEqual(fixture.hint.activateCallCount, 1)
        XCTAssertEqual(fixture.hint.handleCharCalledWith, ["a", "s"])
    }

    func testKeyDecidedForHintModeIsDroppedWhenMainEndedItFirst() {
        enterHintThroughRouter()
        XCTAssertEqual(fixture.key(Key.a, flags: [], character: "a"), .consume)

        // Main selects the target (validation finished) before it gets to the queued key.
        fixture.manager.hintModeDidCancel()
        XCTAssertEqual(fixture.manager.router.read(\.mode), .inactive, "router adopted main's exit at once")
        XCTAssertEqual(fixture.key(Key.b, flags: [], character: "b"), .passThrough, "next key reaches the app")

        fixture.runMain()
        XCTAssertTrue(fixture.hint.handleCharCalledWith.isEmpty, "stale key never typed into a closed filter")
        XCTAssertEqual(fixture.manager.mode, .inactive)
    }

    func testMainExitLosesAgainstNewerRouterDecisionAndConverges() {
        enterHintThroughRouter()
        // Router: Esc, then hold ⌥ + G → grid. Main has applied none of it.
        fixture.key(Key.escape, flags: [])
        fixture.press(Flags.rightOption)
        fixture.key(Key.g, flags: Flags.rightOption)
        XCTAssertEqual(fixture.manager.router.read(\.mode), .grid)

        fixture.manager.hintModeDidCancel() // main's own exit, based on an old generation
        XCTAssertEqual(fixture.manager.router.read(\.mode), .grid, "newer router decision wins")

        fixture.runMain()
        XCTAssertEqual(fixture.manager.mode, .grid)
        XCTAssertEqual(fixture.grid.activateCallCount, 1)
        XCTAssertEqual(fixture.manager.routerMode, .grid)
    }

    func testPairedKeyUpIsConsumedBeforeMainSawTheModeChange() {
        fixture.press(Flags.rightOption)
        fixture.key(Key.f, flags: Flags.rightOption)
        fixture.press([])
        XCTAssertEqual(fixture.key(Key.f, kind: .keyUp, flags: []), .consume, "key-up never reaches the app")
        XCTAssertTrue(fixture.manager.router.read(\.consumedKeyDowns).isEmpty)
        fixture.runMain()
        XCTAssertEqual(fixture.manager.mode, .hint)
    }

    func testMainEndsModeOnDisplayChangeWhileRouterStillThinksHint() {
        enterHintThroughRouter()
        fixture.manager.displayConfigurationDidChange()
        XCTAssertEqual(fixture.manager.router.read(\.mode), .inactive)
        XCTAssertEqual(fixture.key(Key.a, flags: [], character: "a"), .passThrough)
    }

    func testLateClickFromTheMouseTapRevokesTapHints() {
        fixture.press(Flags.rightOption, timestamp: 100)
        fixture.now += 0.05
        fixture.press([], timestamp: 200)
        XCTAssertEqual(fixture.manager.router.read(\.mode), .hint)

        fixture.manager.router.noteMouse(MouseInput(isSynthetic: false, timestamp: 150))
        fixture.runMain()

        XCTAssertEqual(fixture.hint.activateCallCount, 1)
        XCTAssertEqual(fixture.hint.deactivateCallCount, 1)
        XCTAssertEqual(fixture.manager.mode, .inactive)
    }

    func testStopDiscardsQueuedEffects() {
        fixture.press(Flags.rightOption)
        fixture.key(Key.f, flags: Flags.rightOption)
        fixture.manager.stop(reason: .appDisabled)
        fixture.runMain()
        XCTAssertEqual(fixture.hint.activateCallCount, 0)
        XCTAssertEqual(fixture.key(Key.a, flags: []), .passThrough)
    }

    // MARK: - Private

    private var fixture = RaceFixture()

    private func enterHintThroughRouter() {
        fixture.press(Flags.rightOption)
        fixture.key(Key.f, flags: Flags.rightOption)
        fixture.key(Key.f, kind: .keyUp, flags: Flags.rightOption)
        fixture.press([])
        fixture.runMain()
        XCTAssertEqual(fixture.manager.mode, .hint)
    }
}

// MARK: - ManualEffectScheduler

/// Collects main hops; the test decides when "main" runs them.
final class ManualEffectScheduler: InputEffectScheduling {
    // MARK: - Internal

    var pendingCount: Int {
        work.withLock { $0.count }
    }

    func schedule(_ work: @escaping @Sendable () -> Void) {
        self.work.withLock { $0.append(work) }
    }

    @MainActor
    func runAll() {
        while true {
            let batch = work.withLock { pending -> [@Sendable () -> Void] in
                defer { pending.removeAll() }
                return pending
            }
            guard !batch.isEmpty else {
                return
            }
            batch.forEach { $0() }
        }
    }

    // MARK: - Private

    private let work = Mutex<[@Sendable () -> Void]>([])
}

// MARK: - RaceFixture

@MainActor
private final class RaceFixture {
    // MARK: - Lifecycle

    init() {
        let clock = LockedValue<CFTimeInterval>(10)
        self.clock = clock
        settings.keyMapping = [Key.f: .hintMode, Key.g: .gridMode]
        manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: hint,
            gridController: grid,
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
    let grid = MockGridController()
    let scheduler = ManualEffectScheduler()
    var manager: EventTapManager

    var now: CFTimeInterval {
        get { clock.value }
        set { clock.value = newValue }
    }

    /// A flagsChanged on the tap thread.
    @discardableResult
    func press(_ flags: CGEventFlags, timestamp: UInt64 = 0) -> RoutingDecision {
        manager.router.route(KeyInput(kind: .flagsChanged, keyCode: 0x3D, flags: flags, timestamp: timestamp))
    }

    @discardableResult
    func key(
        _ keyCode: UInt16,
        kind: KeyInput.Kind = .keyDown,
        flags: CGEventFlags,
        isAutorepeat: Bool = false,
        character: Character? = nil
    )
        -> RoutingDecision {
        manager.router.route(KeyInput(
            kind: kind, keyCode: keyCode, flags: flags, isAutorepeat: isAutorepeat, character: character
        ))
    }

    func runMain() {
        scheduler.runAll()
    }

    // MARK: - Private

    private let clock: LockedValue<CFTimeInterval>
}

// MARK: - LockedValue

/// A Sendable box for values a test shares with code that may read them from another thread.
final class LockedValue<Value: Sendable>: Sendable {
    // MARK: - Lifecycle

    init(_ value: Value) {
        storage = Mutex(value)
    }

    // MARK: - Internal

    var value: Value {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    // MARK: - Private

    private let storage: Mutex<Value>
}

// MARK: - Key

private enum Key {
    static let a: UInt16 = 0x00
    static let s: UInt16 = 0x01
    static let f: UInt16 = 0x03
    static let g: UInt16 = 0x05
    static let b: UInt16 = 0x0B
    static let escape: UInt16 = 0x35
}

// MARK: - Flags

private enum Flags {
    static let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
}
