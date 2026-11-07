import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - EventTapThreadTests

/// The tap thread itself: where callbacks run, and that stop/drain leaves no thread behind.
@MainActor
final class EventTapThreadTests: XCTestCase {
    // MARK: - Internal

    func testThreadRunsOffMainAtUserInteractiveAndExitsOnStop() async throws {
        let thread = EventTapThread()
        let port = try XCTUnwrap(Self.dummySource())
        XCTAssertTrue(thread.start(sources: [port.source], keepAlive: port))

        let observed = LockedValue<(isMain: Bool, qos: QualityOfService)?>(nil)
        let ran = expectation(description: "work ran on the tap thread")
        XCTAssertTrue(thread.perform {
            observed.value = (Thread.isMainThread, Thread.current.qualityOfService)
            ran.fulfill()
        })
        await fulfillment(of: [ran], timeout: 30) // hang guard, not a timing expectation
        XCTAssertEqual(observed.value?.isMain, false)
        XCTAssertEqual(observed.value?.qos, .userInteractive)

        thread.stop()
        await thread.waitUntilFinished()
        XCTAssertTrue(thread.isFinished)
        XCTAssertFalse(thread.perform {}, "a stopped thread takes no work")
    }

    func testRepeatedStopEndsTheThreadOnce() async throws {
        let thread = EventTapThread()
        let port = try XCTUnwrap(Self.dummySource())
        XCTAssertTrue(thread.start(sources: [port.source], keepAlive: port))
        thread.stop()
        thread.stop()
        await thread.waitUntilFinished()
        XCTAssertTrue(thread.isFinished)
    }

    func testManagerHostsTheTapOnItsThreadAndDrainJoinsIt() async throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        let host = try XCTUnwrap(fixture.manager.tapHost)
        XCTAssertEqual(host.hosting, .dedicatedThread)
        let thread = try XCTUnwrap(host.thread)
        XCTAssertFalse(thread.isFinished)

        fixture.manager.stop(reason: .accessibilityPermissionRevoked)
        XCTAssertNil(fixture.manager.tapHost, "quiesce removes the taps synchronously")
        await fixture.manager.drain()
        XCTAssertTrue(thread.isFinished, "drain returns only after the thread exited")
        XCTAssertTrue(fixture.manager.retiredTapHosts.isEmpty)
    }

    func testRestartAfterStopUsesAFreshThread() async throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        let first = try XCTUnwrap(fixture.manager.tapHost?.thread)
        fixture.manager.stop(reason: .appDisabled)
        await fixture.manager.drain()
        XCTAssertTrue(fixture.manager.start())
        let second = try XCTUnwrap(fixture.manager.tapHost?.thread)
        XCTAssertFalse(first === second)
        XCTAssertTrue(first.isFinished)
        fixture.manager.stop(reason: .appDisabled)
        await fixture.manager.drain()
        XCTAssertTrue(second.isFinished)
    }

    func testSleepKeepsTheTapInstalled() throws {
        let fixture = HostFixture()
        XCTAssertTrue(fixture.manager.start())
        fixture.manager.cancelActiveInteractionForSleep()
        XCTAssertTrue(try XCTUnwrap(fixture.manager.tapHost).isInstalled)
        fixture.manager.stop(reason: .appDisabled)
    }

    func testVIMOptInHostsOnMainAndTogglingMovesTheTap() async {
        let settings = MockSettings()
        settings.vimModeConfig.enabled = true
        let fixture = HostFixture(settings: settings)
        XCTAssertTrue(fixture.manager.start())
        XCTAssertEqual(fixture.manager.tapHost?.hosting, .mainRunLoop)
        XCTAssertNil(fixture.manager.tapHost?.thread)

        settings.vimModeConfig.enabled = false
        await fixture.manager.settingsDidChange()
        XCTAssertEqual(fixture.manager.tapHost?.hosting, .dedicatedThread)
        XCTAssertTrue(fixture.manager.isRunning)
        XCTAssertEqual(fixture.factory.created.count, 4, "a new tap pair, the old one invalidated")

        fixture.manager.stop(reason: .appDisabled)
        await fixture.manager.drain()
        XCTAssertTrue(fixture.factory.allInvalidated)
    }

    /// The core claim of ADR 0011: the keyboard callback answers while main is blocked. If the decision needed
    /// main, the background call would deadlock against the waiting main thread and the hang guard would fire.
    func testKeyboardDecisionNeverWaitsForMain() throws {
        let fixture = HostFixture()
        fixture.settings.keyMapping = [0x20: .moveUp]
        XCTAssertTrue(fixture.manager.start())
        let keyboard = try XCTUnwrap(fixture.factory.keyboardCallback)
        let refcon = LockedValue(UInt(bitPattern: fixture.factory.refcon))
        let decisions = LockedValue<[Bool]>([])
        let done = DispatchSemaphore(value: 0)

        Thread.detachNewThread {
            // swiftlint:disable force_unwrapping
            let proxy = OpaquePointer(bitPattern: 1)!
            let info = UnsafeMutableRawPointer(bitPattern: refcon.value)!
            let modifier = CGEvent(keyboardEventSource: nil, virtualKey: 0x3D, keyDown: true)!
            modifier.flags = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
            let key = CGEvent(keyboardEventSource: nil, virtualKey: 0x20, keyDown: true)!
            // swiftlint:enable force_unwrapping
            key.flags = modifier.flags
            let passedModifier = keyboard(proxy, .flagsChanged, modifier, info) != nil
            let passedKey = keyboard(proxy, .keyDown, key, info) != nil
            decisions.value = [passedModifier, passedKey]
            done.signal()
        }
        // Main is blocked right here until the "tap thread" has its answers.
        XCTAssertEqual(done.wait(timeout: .now() + 30), .success, "hang guard: decision waited for main")
        XCTAssertEqual(decisions.value, [true, false], "modifier passes, bound key consumed — without main")
        XCTAssertTrue(fixture.manager.movementVectors.isEmpty, "effects not applied yet: main was blocked")

        fixture.manager.drainInputEffects()
        XCTAssertNotNil(fixture.manager.movementVectors[0x20])
        fixture.manager.stop(reason: .appDisabled)
    }

    // MARK: - Private

    private final class DummyPort: Sendable {
        // MARK: - Lifecycle

        init?() {
            var shouldFree: DarwinBoolean = false
            guard let port = CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, &shouldFree),
                  let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            else {
                return nil
            }
            self.port = port
            self.source = source
        }

        // MARK: - Internal

        nonisolated(unsafe) let port: CFMachPort
        nonisolated(unsafe) let source: CFRunLoopSource
    }

    private static func dummySource() -> DummyPort? {
        DummyPort()
    }
}
