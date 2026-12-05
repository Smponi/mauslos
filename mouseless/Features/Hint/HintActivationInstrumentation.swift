import Foundation
import os

nonisolated enum HintActivationInstrumentation {
    // MARK: - Internal

    static func started() {
        os_signpost(.event, log: log, name: "Hint Activation Requested")
    }

    /// CPU readiness through AppKit submission; the compositor's visible frame must be measured separately.
    static func submitted(duration: Duration, prepared: Bool) {
        os_signpost(.event, log: log, name: "Hint Overlay Submitted")
        let value = duration.components
        let milliseconds = Double(value.seconds) * 1000 + Double(value.attoseconds) / 1e15
        logger
            .info(
                "Hint activation submitted_ms=\(milliseconds, privacy: .public) prepared=\(prepared, privacy: .public)"
            )
    }

    // MARK: - Private

    private static let log = OSLog(subsystem: "com.phil.mouseless", category: .pointsOfInterest)
    private static let logger = os.Logger(subsystem: "com.phil.mouseless", category: "HintActivation")
}
