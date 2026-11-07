//
//  InputPipelineInstrumentation.swift
//  mouseless
//
//  Signposts for the input pipeline: tap-callback duration and router → main effect latency. Counts and
//  durations only (Invariant 9). Thread-safe: `OSSignposter` and `os.Logger` may be used from the tap thread.
//

import Dispatch
import os

nonisolated enum InputPipelineInstrumentation {
    // MARK: - Internal

    /// Callbacks slower than this are logged: macOS disables taps that stall, and every millisecond is felt as
    /// typing lag system-wide.
    static let slowCallbackThresholdNanoseconds: UInt64 = 5_000_000

    /// Opens the "Tap Callback" interval (event arrives → decision returned).
    static func callbackBegan() -> OSSignpostIntervalState {
        signposter.beginInterval("Tap Callback")
    }

    static func callbackEnded(_ state: OSSignpostIntervalState, startedAt: UInt64, consumed: Bool) {
        signposter.endInterval("Tap Callback", state, "consumed=\(consumed)")
        let elapsed = DispatchTime.now().uptimeNanoseconds &- startedAt
        if elapsed > slowCallbackThresholdNanoseconds {
            logger.warning("Slow event-tap callback duration_us=\(elapsed / 1000, privacy: .public)")
        }
    }

    /// Main applied `count` effects; `enqueuedAt` is when the oldest was queued (uptime ns). Returns that
    /// effect's latency in ns (decision → main).
    @discardableResult
    static func effectsApplied(count: Int, enqueuedAt: UInt64?) -> UInt64? {
        guard let enqueuedAt else {
            return nil
        }
        let latency = DispatchTime.now().uptimeNanoseconds &- enqueuedAt
        signposter.emitEvent(
            "Effects Applied",
            "count=\(count) latency_us=\(latency / 1000)"
        )
        return latency
    }

    /// An effect decided for a mode main had already left (the race ADR 0011 models): dropped on purpose.
    static func staleEffectDropped() {
        signposter.emitEvent("Stale Effect Dropped")
    }

    /// Main's own mode change lost against a newer router decision still in the queue.
    static func modeAdoptionRejected() {
        signposter.emitEvent("Mode Adoption Rejected")
    }

    static func tapDisabled(_ reason: TapDisableReason) {
        switch reason {
        case .timeout: signposter.emitEvent("Tap Disabled", "reason=timeout")
        case .userInput: signposter.emitEvent("Tap Disabled", "reason=userInput")
        }
    }

    // MARK: - Private

    private static let signposter = OSSignposter(subsystem: "com.phil.mouseless", category: "InputPipeline")
    private static let logger = os.Logger(subsystem: "com.phil.mouseless", category: "InputPipeline")
}
