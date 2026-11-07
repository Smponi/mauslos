//
//  EventTapThread.swift
//  mouseless
//
//  A thread that only runs a CFRunLoop for the event taps (ADR 0011).
//

import CoreFoundation
import Foundation
import Synchronization

// MARK: - EventTapThread

/// Owns one `Thread` (QoS `.userInteractive`) whose run loop services the tap sources. Nothing else runs there,
/// so a callback is never queued behind UI work. Start waits once, bounded, for the run loop to exist; stop never
/// waits; `waitUntilFinished` is the drain.
nonisolated final class EventTapThread: Sendable {
    // MARK: - Lifecycle

    init(name: String = "com.phil.mouseless.event-tap") {
        self.name = name
    }

    // MARK: - Internal

    /// How long `start` may wait for the thread's run loop (normally well under a millisecond).
    static let startTimeout: DispatchTimeInterval = .seconds(1)

    var isFinished: Bool {
        state.withLock { $0.isFinished }
    }

    /// Spawns the thread, adds `sources` to its run loop and returns once it runs them. `keepAlive` (the tap
    /// context) is retained by the thread until it exits, so callbacks in flight never outlive their `refcon`.
    func start(sources: [CFRunLoopSource], keepAlive: AnyObject & Sendable) -> Bool {
        let box = RunLoopSources(sources)
        exited.enter()
        let thread = Thread { [self] in
            run(box, keepAlive: keepAlive)
        }
        thread.name = name
        thread.qualityOfService = .userInteractive
        thread.start()
        guard started.wait(timeout: .now() + Self.startTimeout) == .success else {
            stop()
            return false
        }
        return true
    }

    /// Asks the run loop to stop. The taps were invalidated before, so it is idle; returns immediately.
    func stop() {
        let runLoop = state.withLock { state -> RunLoopHandle? in
            state.isStopRequested = true
            return state.runLoop
        }
        if let runLoop {
            CFRunLoopStop(runLoop.runLoop)
            CFRunLoopWakeUp(runLoop.runLoop)
        }
    }

    func waitUntilFinished() async {
        await withCheckedContinuation { continuation in
            exited.notify(queue: .global(qos: .userInitiated)) {
                continuation.resume()
            }
        }
    }

    /// Runs `work` on the tap thread's run loop (diagnostics and lifecycle tests). False when not running.
    @discardableResult
    func perform(_ work: @escaping @Sendable () -> Void) -> Bool {
        guard let runLoop = state.withLock({ $0.isStopRequested ? nil : $0.runLoop }) else {
            return false
        }
        CFRunLoopPerformBlock(runLoop.runLoop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(runLoop.runLoop)
        return true
    }

    // MARK: - Private

    /// `@unchecked Sendable`: `CFRunLoopStop`, `CFRunLoopWakeUp` and `CFRunLoopPerformBlock` are documented as
    /// safe from any thread; the handle is written once by the tap thread and never mutated.
    private final class RunLoopHandle: @unchecked Sendable {
        // MARK: - Lifecycle

        init(_ runLoop: CFRunLoop) {
            self.runLoop = runLoop
        }

        // MARK: - Internal

        let runLoop: CFRunLoop
    }

    /// `@unchecked Sendable`: handed to the new thread exactly once, before it starts; main keeps its own
    /// references only to remove them (also thread-safe on CF run-loop sources).
    private final class RunLoopSources: @unchecked Sendable {
        // MARK: - Lifecycle

        init(_ sources: [CFRunLoopSource]) {
            self.sources = sources
        }

        // MARK: - Internal

        let sources: [CFRunLoopSource]
    }

    private struct State {
        var runLoop: RunLoopHandle?
        var isStopRequested = false
        var isFinished = false
    }

    private let name: String
    private let state = Mutex(State())
    private let started = DispatchSemaphore(value: 0)
    private let exited = DispatchGroup()

    private func run(_ box: RunLoopSources, keepAlive: AnyObject & Sendable) {
        defer {
            withExtendedLifetime(keepAlive) {}
            state.withLock { $0.isFinished = true }
            exited.leave()
        }
        guard let runLoop = CFRunLoopGetCurrent() else {
            // Not observed in practice; `start` times out and reports a tap failure.
            return
        }
        for source in box.sources {
            CFRunLoopAddSource(runLoop, source, .commonModes)
        }
        let stopEarly = state.withLock { state -> Bool in
            state.runLoop = RunLoopHandle(runLoop)
            return state.isStopRequested
        }
        started.signal()
        if !stopEarly {
            repeat {
                // `.finished`: every source is gone (ports invalidated) — nothing left to service.
                let result = CFRunLoopRunInMode(.defaultMode, 1e10, false)
                if result == .finished {
                    break
                }
            } while !state.withLock(\.isStopRequested)
        }
        for source in box.sources {
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
    }
}
