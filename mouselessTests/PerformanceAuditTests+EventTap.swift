import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - PerformanceAuditTests + EventTap

/// Opt-in (`TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1`). Keyboard decision latency while main is busy, before and
/// after ADR 0011. No tap is installed and nothing is posted: a background thread plays the tap thread and calls
/// the real C callback; main is blocked in 100-ms slices with a 2-ms breather between them.
extension PerformanceAuditTests {
    @MainActor
    func testTapDecisionLatencyUnderMainLoad() throws {
        try requireAudit()
        let before = try measureDecisions(count: 100, spacing: 0.007) { manager, _ in
            // ADR 0002 model: the decision runs on main, so it waits for the current main slice to end.
            { type, event in
                DispatchQueue.main.sync {
                    MainActor.assumeIsolated { manager.handleEvent(type: type, event: event) != nil }
                }
            }
        }
        let after = try measureDecisions(count: 2000, spacing: 0.0005) { _, callback in
            // ADR 0011: the tap thread's own callback.
            { type, event in
                callback.call(type, event)
            }
        }
        report("tap_decision_main_blocked_100ms_before_adr0011", samples: before.decisions)
        report("tap_decision_main_blocked_100ms_after_adr0011", samples: after.decisions)
        record(percentiles("tap_decision_before", before.decisions))
        record(percentiles("tap_decision_after", after.decisions))
        record(percentiles("tap_effect_latency_after", after.effects))
        if ProcessInfo.processInfo.environment["MOUSELESS_AUDIT_ASSERT_CONTRACTS"] == "1" {
            XCTAssertLessThan(percentile(after.decisions, 0.99), 1.0, "decision p99 < 1 ms while main is blocked")
        }
    }

    // MARK: - Private

    private struct DecisionSamples {
        var decisions: [Double] = []
        var effects: [Double] = []
    }

    /// Holds the C callback and its refcon for the producer thread. Only plain values cross threads.
    private struct TapCallback: @unchecked Sendable {
        let keyboard: CGEventTapCallBack
        let refcon: UInt

        func call(_ type: CGEventType, _ event: CGEvent) -> Bool {
            // swiftlint:disable:next force_unwrapping
            keyboard(OpaquePointer(bitPattern: 1)!, type, event, UnsafeMutableRawPointer(bitPattern: refcon)) != nil
        }
    }

    @MainActor
    private func measureDecisions(
        count: Int,
        spacing: TimeInterval,
        makeDecider: (EventTapManager, TapCallback) -> @Sendable (CGEventType, CGEvent) -> Bool
    )
        throws -> DecisionSamples {
        let fixture = HostFixture()
        fixture.settings.keyMapping = [0x20: .moveUp]
        XCTAssertTrue(fixture.manager.start())
        defer { fixture.manager.stop(reason: .appDisabled) }
        let callback = try TapCallback(
            keyboard: XCTUnwrap(fixture.factory.keyboardCallback),
            refcon: UInt(bitPattern: fixture.factory.refcon)
        )
        let decide = makeDecider(fixture.manager, callback)
        let samples = LockedValue(DecisionSamples())
        let running = LockedValue(true)
        fixture.manager.onEffectsApplied = { samples.value.effects.append(Double($0) / 1e6) }

        Thread.detachNewThread {
            for index in 0..<count {
                Thread.sleep(forTimeInterval: spacing)
                let duration = Self.timedDecision(index: index, decide: decide)
                samples.value.decisions.append(duration)
            }
            running.value = false
        }
        // Main load: 100-ms slices; effects (and, before, the decisions themselves) run in the breathers.
        while running.value {
            let sliceEnd = Date().addingTimeInterval(0.1)
            while Date() < sliceEnd {}
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
        }
        return samples.value
    }

    /// One press of the bound key (consumed) or an unbound key (passed); returns the decision time in ms.
    nonisolated private static func timedDecision(
        index: Int,
        decide: @Sendable (CGEventType, CGEvent) -> Bool
    )
        -> Double {
        // Cycle: hold right ⌥ (flagsChanged), bound key down (consumed), its key-up (consumed), unbound (passes).
        let option = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
        let step = index % 4
        let keyCode: UInt16 = step == 0 ? 0x3D : (step == 3 ? 0x07 : 0x20)
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: step != 2) else {
            return .nan
        }
        event.flags = option
        let type: CGEventType = step == 0 ? .flagsChanged : (step == 2 ? .keyUp : .keyDown)
        let start = DispatchTime.now().uptimeNanoseconds
        _ = decide(type, event)
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    private func percentile(_ samples: [Double], _ fraction: Double) -> Double {
        let sorted = samples.filter { !$0.isNaN }.sorted()
        guard !sorted.isEmpty else {
            return .nan
        }
        return sorted[min(sorted.count - 1, Int((Double(sorted.count) * fraction).rounded(.up)) - 1)]
    }

    private func percentiles(_ name: String, _ samples: [Double]) -> String {
        let values = [0.5, 0.95, 0.99, 1.0].map { String(format: "%.4f", percentile(samples, $0)) }
        return "\(name) n=\(samples.count) p50_ms=\(values[0]) p95_ms=\(values[1]) p99_ms=\(values[2]) " +
            "max_ms=\(values[3])"
    }
}
