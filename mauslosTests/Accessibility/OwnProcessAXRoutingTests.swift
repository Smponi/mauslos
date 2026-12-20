import ApplicationServices
import Foundation
@testable import mauslos
import Synchronization
import XCTest

// MARK: - OwnProcessAXRoutingTests

/// Regression for the v1.0.0-rc.1 crash: a hint over the setup guide scanned Mauslos's own process from the scanner
/// executor; AppKit answered in-process on that thread and aborted (`_NSAsynchronousPreparation`, SIGABRT).
final class OwnProcessAXRoutingTests: XCTestCase {
    func testOwnProcessCallOffMainHopsToMain() {
        let main = RecordingMainRunner(isMainThread: false)
        let routing = OwnProcessAXRouting(ownPID: 42, main: main)

        XCTAssertEqual(routing.run(for: 42) { 7 }, 7)
        XCTAssertEqual(main.hops, 1)
    }

    func testForeignProcessCallStaysOnScannerThread() {
        let main = RecordingMainRunner(isMainThread: false)
        let routing = OwnProcessAXRouting(ownPID: 42, main: main)

        XCTAssertEqual(routing.run(for: 43) { 7 }, 7)
        XCTAssertEqual(routing.run(for: 0) { 8 }, 8)
        XCTAssertEqual(main.hops, 0)
    }

    func testOwnProcessCallAlreadyOnMainRunsInline() {
        let main = RecordingMainRunner(isMainThread: true)
        let routing = OwnProcessAXRouting(ownPID: 42, main: main)

        XCTAssertEqual(routing.run(for: 42) { 7 }, 7)
        XCTAssertEqual(main.hops, 0)
    }

    /// The live runner really moves the work to the main thread; foreign calls stay where they are.
    func testLiveRunnerExecutesOwnProcessWorkOnMainThread() {
        let routing = OwnProcessAXRouting()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let threads = Mutex<(own: Bool, foreign: Bool)>((false, true))
        let done = expectation(description: "background AX call returned")
        DispatchQueue(label: "test.scanner-executor").async {
            let own = routing.run(for: ownPID) { Thread.isMainThread }
            let foreign = routing.run(for: ownPID &+ 1) { Thread.isMainThread }
            threads.withLock { $0 = (own, foreign) }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)

        let result = threads.withLock { $0 }
        XCTAssertTrue(result.own)
        XCTAssertFalse(result.foreign)
    }

    /// Handles carry their process; a local read, no IPC.
    func testNodeRecordsOwningProcess() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        XCTAssertEqual(SystemAXNode(AXUIElementCreateApplication(ownPID)).pid, ownPID)
        XCTAssertEqual(SystemAXNode(AXUIElementCreateSystemWide()).pid, 0)
    }

    /// The transport routes its element calls. In-process call against the inert test host only, no other app.
    func testTransportRoutesOwnProcessCallsThroughMain() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let main = RecordingMainRunner(isMainThread: false)
        let transport = SystemAccessibilityTransport(routing: OwnProcessAXRouting(ownPID: ownPID, main: main))
        let application = transport.application(pid: ownPID)

        _ = transport.actions(of: application)
        _ = transport.windows(of: application)
        _ = transport.snapshot(of: application, using: .focus)

        XCTAssertEqual(main.hops, 3)
    }
}

// MARK: - RecordingMainRunner

private final class RecordingMainRunner: MainThreadRunning {
    // MARK: - Lifecycle

    init(isMainThread: Bool) {
        self.isMainThread = isMainThread
    }

    // MARK: - Internal

    let isMainThread: Bool

    var hops: Int {
        count.withLock { $0 }
    }

    func runSync<Result>(_ work: () -> Result) -> Result {
        count.withLock { $0 += 1 }
        return work()
    }

    // MARK: - Private

    private let count = Mutex(0)
}
