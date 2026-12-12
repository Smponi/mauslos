import OSLog

/// Count-only Points-of-Interest intervals. No query, title, breadcrumb, PID, or target identity is recorded.
nonisolated enum ActionSearchInstrumentation {
    // MARK: - Internal

    static func begin(candidateCount: Int) -> OSSignpostID {
        let signpostID = OSSignpostID(log: signpostLog)
        os_signpost(
            .begin,
            log: signpostLog,
            name: "Action Search",
            signpostID: signpostID,
            "candidates=%{public}d",
            candidateCount
        )
        return signpostID
    }

    static func complete(_ metrics: ActionSearchMetrics, signpostID: OSSignpostID) {
        os_signpost(
            .end,
            log: signpostLog,
            name: "Action Search",
            signpostID: signpostID,
            "evaluated=%{public}d matched=%{public}d retained=%{public}d comparisons=%{public}d",
            metrics.evaluatedCandidateCount,
            metrics.matchedCandidateCount,
            metrics.retainedMatchCount,
            metrics.rankingComparisonCount
        )
    }

    static func discarded(signpostID: OSSignpostID, cancelled: Bool) {
        os_signpost(
            .end,
            log: signpostLog,
            name: "Action Search",
            signpostID: signpostID,
            "discarded=1 cancelled=%{public}d",
            cancelled ? 1 : 0
        )
    }

    // MARK: - Private

    private static let signpostLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.smponi.mauslos",
        category: .pointsOfInterest
    )
}
