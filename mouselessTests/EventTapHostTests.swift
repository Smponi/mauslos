import CoreGraphics
@testable import mouseless
import Synchronization
import XCTest

// MARK: - EventTapHostTests

/// Tap-pair lifecycle with plain Mach ports instead of taps: run loops, threads and teardown are real, no global
/// event is ever seen (ADR 0010). Callbacks are driven by calling the C function pointers directly.
@MainActor
final class EventTapHostTests: XCTestCase {
    func testStartCreatesFilterAndListenOnlyTapAndEnablesThemLast() async {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())

        XCTAssertEqual(fixture.factory.created, [.keyboard, .mouse])
        XCTAssertEqual(fixture.factory.enableLog.suffix(2).map(\.enabled), [true, true], "enabled last")
        XCTAssertTrue(fixture.manager.isRunning)

        fixture.manager.stop(reason: .appDisabled)
        await fixture.manager.drain()
        XCTAssertFalse(fixture.manager.isRunning)
        XCTAssertTrue(fixture.factory.allInvalidated)
    }

    func testFailedMouseTapRollsBackTheKeyboardTap() async {
        let fixture = HostFixture()
        fixture.factory.failMouseTap = true
        XCTAssertFalse(fixture.manager.start())
        XCTAssertFalse(fixture.manager.isRunning)
        XCTAssertTrue(fixture.factory.allInvalidated)
        await fixture.manager.drain()
    }

    func testMouseCallbackCancelsGestureAndNeverConsumes() throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        let event = try XCTUnwrap(CGEvent(source: nil))

        let mouse = try XCTUnwrap(fixture.factory.mouseCallback)
        let output = mouse(fixture.proxy, .leftMouseDown, event, fixture.factory.refcon)

        XCTAssertNotNil(output, "listen-only: the event is never touched")
        fixture.manager.drainInputEffects()
        XCTAssertEqual(fixture.hint.invalidatePreparationCallCount, 1)
        fixture.manager.stop(reason: .appDisabled)
    }

    func testKeyboardTapDisabledByTimeoutIsReenabledAndCancelsInteraction() throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        fixture.manager.enterGridMode()
        let event = try XCTUnwrap(CGEvent(source: nil))
        let keyboard = try XCTUnwrap(fixture.factory.keyboardCallback)
        let enablesBefore = fixture.factory.enableLog.count

        _ = keyboard(fixture.proxy, .tapDisabledByTimeout, event, fixture.factory.refcon)
        fixture.manager.drainInputEffects()

        XCTAssertEqual(fixture.factory.enableLog.dropFirst(enablesBefore).map(\.tap), [.keyboard])
        XCTAssertEqual(fixture.manager.mode, .inactive)
        XCTAssertEqual(fixture.grid.deactivateCallCount, 1)
        fixture.manager.stop(reason: .appDisabled)
    }

    func testUserInputDisableKeepsTheMode() throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        fixture.manager.enterGridMode()
        let event = try XCTUnwrap(CGEvent(source: nil))
        let keyboard = try XCTUnwrap(fixture.factory.keyboardCallback)

        _ = keyboard(fixture.proxy, .tapDisabledByUserInput, event, fixture.factory.refcon)
        fixture.manager.drainInputEffects()

        XCTAssertEqual(fixture.manager.mode, .grid)
        fixture.manager.stop(reason: .appDisabled)
    }
}

// MARK: - HostFixture

@MainActor
final class HostFixture {
    // MARK: - Lifecycle

    init(settings: MockSettings = MockSettings()) {
        self.settings = settings
        manager = EventTapManager(
            mouseController: MockMouseController(),
            settings: settings,
            hintController: hint,
            gridController: grid,
            actionController: TestActionModeController(),
            scrollController: TestScrollModeController(),
            frameDriver: ManualFrameDriver(),
            tapFactory: factory
        )
    }

    // MARK: - Internal

    let settings: MockSettings
    let hint = MockHintController()
    let grid = MockGridController()
    let factory = FakeEventTapFactory()
    let manager: EventTapManager
    // swiftlint:disable:next force_unwrapping
    let proxy = OpaquePointer(bitPattern: 1)!
}

// MARK: - FakeEventTapFactory

/// Hands out ordinary Mach ports (CFMachPortCreate) so run-loop sources, enable/disable and invalidation behave
/// like the real thing without installing a tap.
final class FakeEventTapFactory: EventTapFactory {
    // MARK: - Internal

    enum Tap: Equatable, Sendable {
        case keyboard
        case mouse
    }

    struct EnableCall: Equatable {
        let tap: Tap
        let enabled: Bool
    }

    var failMouseTap: Bool {
        get { state.withLock { $0.failMouseTap } }
        set { state.withLock { $0.failMouseTap = newValue } }
    }

    var created: [Tap] {
        state.withLock { $0.created.map(\.tap) }
    }

    var enableLog: [EnableCall] {
        state.withLock { $0.enableLog }
    }

    var keyboardCallback: CGEventTapCallBack? {
        state.withLock { $0.keyboardCallback }
    }

    var mouseCallback: CGEventTapCallBack? {
        state.withLock { $0.mouseCallback }
    }

    var refcon: UnsafeMutableRawPointer? {
        state.withLock { $0.refcon }
    }

    var allInvalidated: Bool {
        state.withLock { $0.created.allSatisfy { !CFMachPortIsValid($0.port.port) } }
    }

    func makeKeyboardTap(callback: CGEventTapCallBack, refcon: UnsafeMutableRawPointer) -> CFMachPort? {
        let port = Self.makePort()
        state.withLock {
            $0.keyboardCallback = callback
            $0.refcon = refcon
            $0.created.append((.keyboard, TapPort(port)))
        }
        return port
    }

    func makeMouseTap(callback: CGEventTapCallBack, refcon _: UnsafeMutableRawPointer) -> CFMachPort? {
        guard !failMouseTap else {
            return nil
        }
        let port = Self.makePort()
        state.withLock {
            $0.mouseCallback = callback
            $0.created.append((.mouse, TapPort(port)))
        }
        return port
    }

    func setEnabled(_ port: TapPort, _ enabled: Bool) {
        state.withLock { state in
            guard let tap = state.created.first(where: { $0.port.port === port.port })?.tap else {
                return
            }
            state.enableLog.append(EnableCall(tap: tap, enabled: enabled))
        }
    }

    // MARK: - Private

    private struct State {
        var failMouseTap = false
        var created: [(tap: Tap, port: TapPort)] = []
        var enableLog: [EnableCall] = []
        var keyboardCallback: CGEventTapCallBack?
        var mouseCallback: CGEventTapCallBack?
        var refcon: UnsafeMutableRawPointer?
    }

    private let state = Mutex(State())

    private static func makePort() -> CFMachPort {
        var shouldFree: DarwinBoolean = false
        // swiftlint:disable:next force_unwrapping
        return CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, &shouldFree)!
    }
}
