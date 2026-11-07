import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - InputRouterTests

/// The pure router (ADR 0011): decisions and effects for one event at a time, no threads, no main, no clock.
final class InputRouterTests: XCTestCase {
    // MARK: - Internal

    override func setUp() {
        super.setUp()
        router = InputRouter()
        router.snapshot.keyMapping = [Key.f: .hintMode, Key.g: .gridMode, Key.u: .moveUp, Key.s: .scrollMode]
        router.start()
    }

    // MARK: Command layer

    func testEntryRuleOpensLayerAndBoundKeyIsConsumedAndPaired() {
        XCTAssertEqual(flags(Flags.rightOption), .passThrough)
        XCTAssertEqual(router.mode, .command)
        XCTAssertEqual(takeEffects(), [.enteredCommandLayer])

        XCTAssertEqual(key(Key.u, .keyDown), .consume)
        XCTAssertTrue(router.consumedKeyDowns.contains(Key.u))
        XCTAssertEqual(takeEffects(), [.commandAction(.moveUp, keyCode: Key.u)])

        XCTAssertEqual(key(Key.u, .keyUp), .consume)
        XCTAssertEqual(takeEffects(), [.motionKeyReleased(keyCode: Key.u)])
    }

    func testUnboundKeyPassesInsideTheLayer() {
        flags(Flags.rightOption)
        XCTAssertEqual(key(Key.x, .keyDown), .passThrough)
        XCTAssertFalse(router.consumedKeyDowns.contains(Key.x))
    }

    func testForeignModifierClosesLayerWithEffect() {
        flags(Flags.rightOption)
        _ = takeEffects()
        flags([Flags.rightOption, .maskCommand])
        XCTAssertEqual(router.mode, .inactive)
        XCTAssertEqual(takeEffects(), [.exited(.command, .layerReleased)])
    }

    func testModeKeyEntersModeSynchronouslySoTheNextKeyIsConsumed() {
        flags(Flags.rightOption)
        XCTAssertEqual(key(Key.f, .keyDown), .consume)
        XCTAssertEqual(router.mode, .hint, "no main round trip needed")
        XCTAssertEqual(key(Key.a, .keyDown, flags: [], character: "a"), .consume)
        let effects = takeEffects()
        XCTAssertEqual(effects.suffix(2), [
            .entered(.hint(drag: false)),
            .modeKey(.hint, KeyInput(kind: .keyDown, keyCode: Key.a, flags: [], character: "a")),
        ])
    }

    func testDisabledModeKeyIsConsumedWithoutEntering() {
        router.snapshot.hintModeEnabled = false
        flags(Flags.rightOption)
        XCTAssertEqual(key(Key.f, .keyDown), .consume)
        XCTAssertEqual(router.mode, .command)
    }

    func testClickConfigKeyWinsOverModeEntry() {
        router.snapshot.clickConfigKeys.insert(Key.f)
        flags(Flags.rightOption)
        XCTAssertEqual(key(Key.f, .keyDown), .consume)
        XCTAssertEqual(router.mode, .command)
    }

    // MARK: Pairing

    func testPairedKeyUpAndRepeatsSurviveModeChanges() {
        flags(Flags.rightOption)
        key(Key.f, .keyDown)
        XCTAssertEqual(router.mode, .hint)
        XCTAssertEqual(key(Key.f, .keyDown, isAutorepeat: true), .consume)
        XCTAssertEqual(key(Key.f, .keyUp, flags: []), .consume)
        XCTAssertTrue(router.consumedKeyDowns.isEmpty)
    }

    func testFreshKeyDownHealsLostKeyUp() {
        router.consumedKeyDowns.insert(Key.u)
        XCTAssertEqual(key(Key.u, .keyDown, flags: []), .passThrough)
        XCTAssertFalse(router.consumedKeyDowns.contains(Key.u))
    }

    // MARK: Special modes

    func testHintConsumesEverythingAndEscapeExitsAtOnce() {
        router.enterMode(.hint(drag: false))
        _ = takeEffects()
        XCTAssertEqual(flags([]), .consume)
        XCTAssertEqual(key(Key.escape, .keyDown, flags: []), .consume)
        XCTAssertEqual(router.mode, .inactive)
        XCTAssertEqual(takeEffects(), [.exited(.hint, .cancellation)])
        XCTAssertEqual(key(Key.x, .keyDown, flags: []), .passThrough, "typing right after Esc reaches the app")
    }

    func testScrollExitKeysAndActionPassThrough() {
        for exitKey in [Key.escape, Key.space, Key.returnKey] {
            router.enterMode(.scroll)
            _ = takeEffects()
            XCTAssertEqual(key(exitKey, .keyDown, flags: []), .consume)
            XCTAssertEqual(takeEffects(), [.exited(.scroll, .completion)])
        }
        router.enterMode(.action)
        XCTAssertEqual(key(Key.a, .keyDown, flags: []), .passThrough)
        XCTAssertEqual(flags(.maskCommand), .passThrough)
    }

    func testGridEscapeBoundToMovementIsLeftToMain() {
        router.snapshot.keyMapping[Key.escape] = .moveLeft
        router.enterMode(.grid(drag: false))
        _ = takeEffects()
        key(Key.escape, .keyDown, flags: [])
        XCTAssertEqual(router.mode, .grid)
        XCTAssertEqual(takeEffects().count, 1)
    }

    // MARK: Activation tap

    func testTapEntersHintsAndSecondTapLeaves() {
        XCTAssertEqual(tap(), .passThrough)
        XCTAssertEqual(router.mode, .hint)
        XCTAssertTrue(takeEffects().contains(.entered(.activationTap)))
        XCTAssertEqual(tap(), .consume)
        XCTAssertEqual(router.mode, .inactive)
    }

    func testUserClickInsideTheWindowCancelsTheTap() {
        flags(Flags.rightOption, timestamp: 100)
        router.noteMouse(MouseInput(isSynthetic: false, timestamp: 150))
        now += 0.05
        flags([], timestamp: 200)
        XCTAssertEqual(router.mode, .inactive)
    }

    func testClickBeforeThePressDeliveredLateDoesNotCancel() {
        flags(Flags.rightOption, timestamp: 100)
        router.noteMouse(MouseInput(isSynthetic: false, timestamp: 90))
        now += 0.05
        flags([], timestamp: 200)
        XCTAssertEqual(router.mode, .hint)
    }

    func testOwnSyntheticClickNeverCancelsTheTap() {
        flags(Flags.rightOption, timestamp: 100)
        router.noteMouse(MouseInput(isSynthetic: true, timestamp: 150))
        now += 0.05
        flags([], timestamp: 200)
        XCTAssertEqual(router.mode, .hint)
    }

    func testClickInsideTheWindowDeliveredAfterReleaseRevokesHints() {
        flags(Flags.rightOption, timestamp: 100)
        now += 0.05
        flags([], timestamp: 200)
        XCTAssertEqual(router.mode, .hint)
        _ = takeEffects()

        router.noteMouse(MouseInput(isSynthetic: false, timestamp: 150))

        XCTAssertEqual(router.mode, .inactive)
        XCTAssertEqual(takeEffects(), [.exited(.hint, .lateMouseInput)])
    }

    func testClickAfterTheReleaseKeepsHints() {
        flags(Flags.rightOption, timestamp: 100)
        now += 0.05
        flags([], timestamp: 200)
        router.noteMouse(MouseInput(isSynthetic: false, timestamp: 250))
        router.noteMouse(MouseInput(isSynthetic: false, timestamp: 150))
        XCTAssertEqual(router.mode, .hint, "a later event closed the window; reordering beyond it is ignored")
    }

    // MARK: Main → router

    func testAdoptAcceptsOnlyTheCurrentGeneration() {
        router.enterMode(.hint(drag: false))
        let mainGeneration = router.generation
        router.leaveMode(.cancellation) // router moved on (Esc) before main reported its own exit

        XCTAssertNil(router.adopt(.inactive, basedOn: mainGeneration))
        let current = router.generation
        XCTAssertEqual(router.adopt(.grid, basedOn: current), current + 1)
        XCTAssertEqual(router.mode, .grid)
        XCTAssertEqual(router.adopt(.grid, basedOn: current + 1), current + 1, "same mode: no new generation")
    }

    // MARK: Lifecycle and tap health

    func testStoppedRouterPassesEverythingWithoutEffects() {
        router.stop()
        XCTAssertEqual(flags(Flags.rightOption), .passThrough)
        XCTAssertEqual(key(Key.u, .keyDown), .passThrough)
        XCTAssertTrue(takeEffects().isEmpty)
    }

    func testTimeoutEndsTheModeUserInputDoesNot() {
        router.enterMode(.grid(drag: false))
        router.tapWasDisabled(.userInput)
        XCTAssertEqual(router.mode, .grid)
        router.tapWasDisabled(.timeout)
        XCTAssertEqual(router.mode, .inactive)
        XCTAssertEqual(takeEffects().suffix(2), [.tapReenabled(.userInput), .tapReenabled(.timeout)])
    }

    func testPrecisionEffectOnlyOnChange() {
        flags([Flags.rightOption, .maskShift])
        flags([Flags.rightOption, .maskShift])
        flags(Flags.rightOption)
        let precision = takeEffects().filter {
            if case .precisionChanged = $0 {
                return true
            }
            return false
        }
        XCTAssertEqual(precision, [.precisionChanged(true), .precisionChanged(false)])
    }

    // MARK: - Private

    private var router = InputRouter()
    private var now: CFTimeInterval = 10

    @discardableResult
    private func flags(_ flags: CGEventFlags, timestamp: UInt64 = 0) -> RoutingDecision {
        router.route(
            KeyInput(kind: .flagsChanged, keyCode: 0x3D, flags: flags, timestamp: timestamp),
            now: now
        ) { false }
    }

    @discardableResult
    private func key(
        _ keyCode: UInt16,
        _ kind: KeyInput.Kind,
        flags: CGEventFlags = Flags.rightOption,
        isAutorepeat: Bool = false,
        character: Character? = nil
    )
        -> RoutingDecision {
        router.route(
            KeyInput(kind: kind, keyCode: keyCode, flags: flags, isAutorepeat: isAutorepeat, character: character),
            now: now
        ) { false }
    }

    @discardableResult
    private func tap() -> RoutingDecision {
        flags(Flags.rightOption)
        now += 0.1
        let decision = flags([])
        now += 1
        return decision
    }

    private func takeEffects() -> [InputEffect] {
        defer { router.outbox.removeAll() }
        return router.outbox.map(\.effect)
    }
}

// MARK: - Key

private enum Key {
    static let a: UInt16 = 0x00
    static let s: UInt16 = 0x01
    static let f: UInt16 = 0x03
    static let g: UInt16 = 0x05
    static let x: UInt16 = 0x07
    static let u: UInt16 = 0x20
    static let returnKey: UInt16 = 0x24
    static let space: UInt16 = 0x31
    static let escape: UInt16 = 0x35
}

// MARK: - Flags

private enum Flags {
    static let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
}
