import Foundation
import os

/// Points-of-Interest events and count-only metrics. No labels, text, paths,
/// coordinates, or other accessibility payloads are emitted.
nonisolated enum AccessibilityScanInstrumentation {
    // MARK: - Internal

    static func begin() {
        os_signpost(.begin, log: signpostLog, name: "Accessibility Scan")
    }

    static func firstUsefulResult() {
        os_signpost(.event, log: signpostLog, name: "First Useful Result")
    }

    static func complete(_ metrics: ScanMetrics) {
        os_signpost(.end, log: signpostLog, name: "Accessibility Scan")
        let firstUseful = metrics.firstUsefulResultNanoseconds ?? 0
        logger.info("Scan latency duration_ns=\(metrics.totalDurationNanoseconds, privacy: .public)")
        logger.info("Scan latency first_ns=\(firstUseful, privacy: .public)")
        logger.info("Scan counts visited=\(metrics.visitedNodes, privacy: .public)")
        logger.info("Scan counts ax_calls=\(metrics.axCalls, privacy: .public)")
        logger.info("Scan counts batch_calls=\(metrics.axBatchCalls, privacy: .public)")
        logger.info("Scan counts requested_attributes=\(metrics.axRequestedAttributes, privacy: .public)")
        logger.info("Scan output results=\(metrics.resultCount, privacy: .public)")
    }

    static func cancelled() {
        os_signpost(.event, log: signpostLog, name: "Scan Cancelled")
        os_signpost(.end, log: signpostLog, name: "Accessibility Scan")
        logger.info("Accessibility scan cancelled")
    }

    static func failed() {
        os_signpost(.end, log: signpostLog, name: "Accessibility Scan")
        logger.info("Accessibility scan failed before commit")
    }

    static func staleDiscarded() {
        os_signpost(.event, log: signpostLog, name: "Stale Result Discarded")
        logger.info("Stale accessibility result discarded")
    }

    static func cancellationRequested() {
        os_signpost(.event, log: signpostLog, name: "Cancellation Requested")
        logger.info("Accessibility cancellation requested")
    }

    // MARK: - Private

    private static let signpostLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.smponi.mauslos",
        category: .pointsOfInterest
    )
    private static let logger = os.Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.smponi.mauslos",
        category: "AccessibilityScan"
    )
}
