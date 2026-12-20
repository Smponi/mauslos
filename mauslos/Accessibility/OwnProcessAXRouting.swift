import Foundation

// MARK: - MainThreadRunning

/// Seam for the main-thread hop of own-process AX calls; tests inject a recording fake.
nonisolated protocol MainThreadRunning: Sendable {
    var isMainThread: Bool { get }
    func runSync<Result>(_ work: () -> Result) -> Result
}

// MARK: - MainQueueRunner

nonisolated struct MainQueueRunner: MainThreadRunning {
    var isMainThread: Bool {
        Thread.isMainThread
    }

    func runSync<Result>(_ work: () -> Result) -> Result {
        DispatchQueue.main.sync(execute: work)
    }
}

// MARK: - OwnProcessAXRouting

/// Where an AX call may run. A request to another process is Mach IPC and stays on the scanner executor
/// (hard invariant 1). A request to Mauslos's own process is not IPC: AppKit answers it in-process, on the
/// calling thread, by running its accessibility code (`NSView` frames, `NSImageView` images, button actions).
/// Off main that trips AppKit's main-thread assertions (`_NSAsynchronousPreparation`, SIGABRT) — the crash when
/// a hint was requested over the setup guide or Settings. Own-process calls therefore hop to main, synchronously.
/// Deadlock-free because main never waits synchronously for the scanner executor (hard invariant 6).
nonisolated struct OwnProcessAXRouting: Sendable {
    // MARK: - Lifecycle

    init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier, main: any MainThreadRunning = MainQueueRunner()) {
        self.ownPID = ownPID
        self.main = main
    }

    // MARK: - Internal

    let ownPID: pid_t

    func needsMainThread(pid: pid_t) -> Bool {
        pid == ownPID && !main.isMainThread
    }

    func run<Result>(for pid: pid_t, _ work: () -> Result) -> Result {
        needsMainThread(pid: pid) ? main.runSync(work) : work()
    }

    // MARK: - Private

    private let main: any MainThreadRunning
}
