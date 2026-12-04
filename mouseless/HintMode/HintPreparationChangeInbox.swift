import Synchronization

// MARK: - HintPreparationChangeInbox

/// AX notifications for hint preparation, coalesced before they reach main. The observer callback (any thread)
/// advances the epochs itself, for every notification; this only decides whether main needs a hop:
/// - `.content` has its own burst (`content`, never the event tap's activity): only the first notification of a
///   burst asks for a hop, later ones just move the quiet deadline. Own instance, so a content flood during an
///   active interaction cannot open the input burst `pause()` ended — the next click or key must still revoke.
/// - `.context` is never swallowed: notifications that arrive before main runs share one hop, and that hop
///   delivers `.context` once any context notification joined it (it cancels an active interaction).
/// No allocation on any path; the caller allocates the hop only when `post` returns true.
nonisolated final class HintPreparationChangeInbox: Sendable {
    // MARK: - Lifecycle

    init(content: PreparationActivity) {
        self.content = content
    }

    // MARK: - Internal

    /// Content burst: recorded by the callback, closed by preparation's quiet timer together with the input burst.
    let content: PreparationActivity

    /// Records one notification. True when the caller must schedule one main hop that calls `take()`.
    func post(_ change: AccessibilityChange) -> Bool {
        if change == .content, !content.record() {
            // Burst already open: its first notification's hop or the quiet timer is behind it.
            return false
        }
        return pending.withLock { pending in
            pending.change = pending.change == .context ? .context : change
            guard !pending.isHopScheduled else {
                return false
            }
            pending.isHopScheduled = true
            return true
        }
    }

    /// Main: the merged change since the last hop; the next notification schedules a new hop.
    func take() -> AccessibilityChange? {
        pending.withLock { pending in
            defer { pending = Pending() }
            return pending.change
        }
    }

    // MARK: - Private

    private struct Pending {
        var change: AccessibilityChange?
        var isHopScheduled = false
    }

    private let pending = Mutex(Pending())
}
