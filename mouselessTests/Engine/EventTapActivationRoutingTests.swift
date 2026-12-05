import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - EventTapActivationRoutingTests

/// Activation model end to end through `handleEvent`: entry/in-layer rules, input conflicts that must pass,
/// key-down/key-up pairing and the tap gesture. Key codes are physical (US names).
@MainActor
final class EventTapActivationRoutingTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        fixture = RoutingFixture()
    }

    // MARK: Hold → command layer

    func testRightOptionHoldDrivesBoundKeys() {
        XCTAssertTrue(fixture.flags(TestFlags.rightOption), "modifier changes always reach apps")
        XCTAssertEqual(fixture.manager.mode, .command)

        XCTAssertFalse(fixture.key(Key.j, down: true, flags: TestFlags.rightOption))
        XCTAssertNotNil(fixture.manager.movementVectors[Key.j])
        XCTAssertFalse(fixture.key(Key.j, down: false, flags: TestFlags.rightOption))
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty)
        XCTAssertTrue(fixture.manager.consumedKeyDowns.isEmpty)
    }

    func testLeftOptionKeepsTypingCharactersAndDeadKeys() {
        // DE: ⌥E €, ⌥L @, ⌥5 [, ⌥Space NBSP. US dead keys: ⌥E ´, ⌥U ¨, ⌥I ˆ.
        fixture.flags(TestFlags.leftOption)
        for keyCode in [Key.e, Key.l, Key.five, Key.space, Key.u, Key.i] {
            XCTAssertTrue(fixture.key(keyCode, down: true, flags: TestFlags.leftOption), "key 0x\(keyCode)")
            XCTAssertTrue(fixture.key(keyCode, down: false, flags: TestFlags.leftOption))
        }
        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertTrue(fixture.mouse.clicks.isEmpty)
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty)
    }

    func testCommandOptionShortcutsPassUnderExactMatch() {
        // ⌘⌥I (DevTools), ⌘⌥V (Finder move), ⌘⌥Space (Finder search) — with the default and with either-side ⌥.
        for activation in [ActivationModifierSet.default, .legacyDefault] {
            fixture = RoutingFixture()
            fixture.settings.activationModifiers = activation
            fixture.settings.keyMapping[Key.v] = .scrollDown
            fixture.settings.keyMapping[Key.i] = .moveUp
            let flags: CGEventFlags = [TestFlags.rightOption, TestFlags.leftCommand]
            fixture.flags(TestFlags.rightOption)
            fixture.flags(flags)
            for keyCode in [Key.i, Key.v, Key.space] {
                XCTAssertTrue(fixture.key(keyCode, down: true, flags: flags), "\(activation.descriptiveLabel)")
                XCTAssertTrue(fixture.key(keyCode, down: false, flags: flags))
            }
            XCTAssertEqual(fixture.manager.mode, .inactive)
        }
    }

    func testWindowManagerArrowShortcutsPass() {
        // Rectangle: ⌃⌥← with Fn + numeric pad bits, as real arrow events carry them.
        let arrowFlags: CGEventFlags = [
            TestFlags.leftControl, TestFlags.rightOption, TestFlags.functionKey, TestFlags.numericPad,
        ]
        fixture.flags([TestFlags.leftControl, TestFlags.rightOption])
        XCTAssertTrue(fixture.key(Key.leftArrow, down: true, flags: arrowFlags))
        XCTAssertEqual(fixture.manager.mode, .inactive)

        fixture = RoutingFixture()
        fixture.settings.activationModifiers = ActivationModifierSet(keys: [.control, .option])
        fixture.flags([TestFlags.leftControl, TestFlags.leftOption])
        XCTAssertTrue(fixture.key(Key.leftArrow, down: true, flags: arrowFlags), "unbound key passes in the layer")
    }

    func testCommandAfterEntryLeavesLayerAndStopsMotion() {
        fixture.flags(TestFlags.rightOption)
        fixture.key(Key.j, down: true, flags: TestFlags.rightOption)
        XCTAssertTrue(fixture.frames.isRunning)

        let commandOption: CGEventFlags = [TestFlags.rightOption, TestFlags.leftCommand]
        fixture.flags(commandOption)

        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty)
        XCTAssertFalse(fixture.frames.isRunning)
        XCTAssertTrue(fixture.key(Key.i, down: true, flags: commandOption), "⌘⌥I reaches the app")
        XCTAssertFalse(fixture.key(Key.j, down: false, flags: commandOption), "paired key-up stays consumed")
    }

    func testShiftAfterEntryKeepsLayer() {
        fixture.flags(TestFlags.rightOption)
        let shifted: CGEventFlags = [TestFlags.rightOption, TestFlags.leftShift]
        fixture.flags(shifted)
        XCTAssertEqual(fixture.manager.mode, .command)
        XCTAssertFalse(fixture.key(Key.j, down: true, flags: shifted))
    }

    func testShiftBeforeActivationDoesNotEnter() {
        let shifted: CGEventFlags = [TestFlags.leftShift, TestFlags.rightOption]
        fixture.flags(TestFlags.leftShift)
        fixture.flags(shifted)
        XCTAssertTrue(fixture.key(Key.e, down: true, flags: shifted), "⇧⌥E types its character")
        XCTAssertEqual(fixture.manager.mode, .inactive)
    }

    func testSupersetPolicyKeepsLegacyBehavior() {
        fixture.settings.activationMatchPolicy = .superset
        let flags: CGEventFlags = [TestFlags.rightOption, TestFlags.leftCommand]
        fixture.flags(flags)
        XCTAssertFalse(fixture.key(Key.j, down: true, flags: flags))
    }

    // MARK: Key-down / key-up pairing

    func testKeyUpAndRepeatsAfterModifierReleaseAreConsumed() {
        fixture.flags(TestFlags.rightOption)
        fixture.key(Key.j, down: true, flags: TestFlags.rightOption)
        fixture.flags([])

        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty, "releasing the layer stops the pointer")
        XCTAssertFalse(fixture.key(Key.j, down: true, flags: [], autorepeat: true), "no 'jjj' after release")
        XCTAssertFalse(fixture.key(Key.j, down: false, flags: []))
        XCTAssertTrue(fixture.key(Key.j, down: true, flags: []), "next real press types again")
    }

    func testKeyUpAfterModeChangeIsConsumed() {
        fixture.settings.keyMapping[Key.a] = .actionMode
        fixture.flags(TestFlags.rightOption)
        XCTAssertFalse(fixture.key(Key.f, down: true, flags: TestFlags.rightOption))
        XCTAssertEqual(fixture.manager.mode, .hint)
        XCTAssertFalse(fixture.key(Key.f, down: true, flags: TestFlags.rightOption, autorepeat: true))
        XCTAssertEqual(fixture.hint.handleCharCallCount, 0, "a held F must not type into the hint filter")
        XCTAssertFalse(fixture.key(Key.f, down: false, flags: []))

        fixture.manager.exitHintMode()
        fixture.flags(TestFlags.rightOption)
        XCTAssertFalse(fixture.key(Key.a, down: true, flags: TestFlags.rightOption))
        XCTAssertEqual(fixture.manager.mode, .action)
        XCTAssertFalse(fixture.key(Key.a, down: false, flags: TestFlags.rightOption), "panel never sees a stray key-up")
    }

    func testKeyUpOfPressTheAppSawPassesThrough() {
        XCTAssertTrue(fixture.key(Key.j, down: true, flags: []))
        fixture.flags(TestFlags.rightOption)
        XCTAssertTrue(fixture.key(Key.j, down: false, flags: TestFlags.rightOption))
    }

    func testLostKeyUpHealsOnNextPress() {
        fixture.manager.consumedKeyDowns.insert(Key.j)
        XCTAssertTrue(fixture.key(Key.j, down: true, flags: []))
        XCTAssertFalse(fixture.manager.consumedKeyDowns.contains(Key.j))
    }

    // MARK: Tap → hints

    func testTapShowsHintsAndSecondTapHidesThem() {
        XCTAssertTrue(fixture.tap(duration: 0.1), "release passes when hints open")
        XCTAssertEqual(fixture.manager.mode, .hint)
        XCTAssertEqual(fixture.hint.activateCallCount, 1)

        XCTAssertFalse(fixture.tap(duration: 0.1), "hint mode swallowed the press, so the release too")
        XCTAssertEqual(fixture.manager.mode, .inactive)
    }

    func testHoldWithoutKeyDoesNotShowHints() {
        fixture.tap(duration: 0.6)
        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertEqual(fixture.hint.activateCallCount, 0)
    }

    func testThresholdComesFromSettings() {
        fixture.settings.activationTapThreshold = 0.4
        fixture.tap(duration: 0.35)
        XCTAssertEqual(fixture.manager.mode, .hint)
    }

    func testTapIsCancelledByOtherInput() {
        let interruptions: [(String, (RoutingFixture) -> Void)] = [
            ("unbound key", { $0.key(Key.x, down: true, flags: TestFlags.rightOption) }),
            ("bound key", { $0.key(Key.j, down: true, flags: TestFlags.rightOption) }),
            ("key repeat", { $0.key(Key.x, down: true, flags: TestFlags.rightOption, autorepeat: true) }),
            ("second modifier", { $0.flags([TestFlags.rightOption, TestFlags.leftCommand]) }),
            ("mouse click", { $0.mouse(.leftMouseDown) }),
            ("scroll", { $0.mouse(.scrollWheel) }),
            ("tap re-enable", { _ = $0.manager.reenableTapIfNeeded(type: .tapDisabledByTimeout) }),
        ]
        for (name, interrupt) in interruptions {
            fixture = RoutingFixture()
            fixture.flags(TestFlags.rightOption)
            fixture.now += 0.05
            interrupt(fixture)
            fixture.now += 0.05
            fixture.flags([])
            XCTAssertEqual(fixture.hint.activateCallCount, 0, name)
        }
    }

    func testTapIgnoredUnderSecureInputOrWhenDisabled() {
        fixture.secureInput = true
        fixture.tap(duration: 0.1)
        XCTAssertEqual(fixture.manager.mode, .inactive)

        fixture = RoutingFixture()
        fixture.settings.tapToShowHints = false
        fixture.tap(duration: 0.1)
        XCTAssertEqual(fixture.manager.mode, .inactive)

        fixture = RoutingFixture()
        fixture.settings.hintModeEnabled = false
        fixture.tap(duration: 0.1)
        XCTAssertEqual(fixture.manager.mode, .inactive)
    }

    func testTapOfOtherSideDoesNothing() {
        fixture.flags(TestFlags.leftOption)
        fixture.now += 0.1
        fixture.flags([])
        XCTAssertEqual(fixture.hint.activateCallCount, 0)
    }

    func testQuiesceForgetsPairsAndGesture() {
        fixture.flags(TestFlags.rightOption)
        fixture.key(Key.j, down: true, flags: TestFlags.rightOption)
        fixture.manager.stop(reason: .appDisabled)
        XCTAssertTrue(fixture.manager.consumedKeyDowns.isEmpty)
        XCTAssertNil(fixture.manager.activationGesture.armedAt)
    }

    // MARK: - Private

    private var fixture = RoutingFixture()
}

// MARK: - Key

private enum Key {
    static let a: UInt16 = 0x00
    static let e: UInt16 = 0x0E
    static let f: UInt16 = 0x03
    static let i: UInt16 = 0x22
    static let j: UInt16 = 0x26
    static let l: UInt16 = 0x25
    static let u: UInt16 = 0x20
    static let v: UInt16 = 0x09
    static let x: UInt16 = 0x07
    static let five: UInt16 = 0x17
    static let space: UInt16 = 0x31
    static let leftArrow: UInt16 = 0x7B
}

// MARK: - RoutingFixture

@MainActor
private final class RoutingFixture {
    // MARK: - Lifecycle

    init() {
        let clockBox = Box(0.0)
        let secureBox = Box(false)
        self.clockBox = clockBox
        self.secureBox = secureBox
        manager = EventTapManager(
            mouseController: mouse,
            settings: settings,
            hintController: hint,
            gridController: MockGridController(),
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController(),
            frameDriver: frames,
            clock: { clockBox.value },
            isSecureInputEnabled: { secureBox.value }
        )
        manager.isRunning = true
    }

    // MARK: - Internal

    let settings = MockSettings()
    let mouse = MockMouseController()
    let hint = MockHintController()
    let frames = ManualFrameDriver()
    var manager: EventTapManager

    var now: CFTimeInterval {
        get { clockBox.value }
        set { clockBox.value = newValue }
    }

    var secureInput: Bool {
        get { secureBox.value }
        set { secureBox.value = newValue }
    }

    /// Returns true when the event passes to apps.
    @discardableResult
    func flags(_ flags: CGEventFlags) -> Bool {
        let event = CGEvent(source: nil) ?? CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)
        guard let event else {
            XCTFail("event")
            return false
        }
        event.flags = flags
        manager.refreshRoutingSnapshot() // settings may have changed since the last event
        return manager.handleEvent(type: .flagsChanged, event: event) != nil
    }

    @discardableResult
    func key(_ keyCode: UInt16, down: Bool, flags: CGEventFlags, autorepeat: Bool = false) -> Bool {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down) else {
            XCTFail("event")
            return false
        }
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: autorepeat ? 1 : 0)
        manager.refreshRoutingSnapshot() // settings may have changed since the last event
        return manager.handleEvent(type: down ? .keyDown : .keyUp, event: event) != nil
    }

    func mouse(_ type: CGEventType) {
        guard let event = CGEvent(source: nil) else {
            return XCTFail("event")
        }
        manager.refreshRoutingSnapshot() // settings may have changed since the last event
        _ = manager.handleEvent(type: type, event: event)
    }

    /// Press and release the default activation (right ⌥); returns whether the release passed.
    @discardableResult
    func tap(duration: CFTimeInterval) -> Bool {
        flags(TestFlags.rightOption)
        now += duration
        let passed = flags([])
        now += 1
        return passed
    }

    // MARK: - Private

    private final class Box<Value> {
        // MARK: - Lifecycle

        init(_ value: Value) {
            self.value = value
        }

        // MARK: - Internal

        var value: Value
    }

    private let clockBox: Box<CFTimeInterval>
    private let secureBox: Box<Bool>
}
