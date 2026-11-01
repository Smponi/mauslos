# Action Mode performance

> **Archived (historical, 2026-11-01):** pre-streaming state (2026-09-05). Wrong today: "the current scan completes before results are committed" and "query updates still wait 30 ms" — Action Mode now streams cumulative snapshots and has no fixed query delay. Current: [hint-preparation-and-action-streaming.md](../hint-preparation-and-action-streaming.md), [action-search-pipeline.md](../action-search-pipeline.md).

> read_when: debugging Action Mode lag, modifying ActionSearchWorker/HintOverlay/ActionOverlay, adding ActionItem data

Action Mode presents a SwiftUI result palette and a separate AppKit hint overlay.
The current scan completes before results are committed. A metric named
`firstUsefulResultNanoseconds` measures the first candidate found, not the first visible result.

## Scan and search

`AccessibilityScanner` confines AX work to one serial executor. `LatestScanCoordinator` guards
commits using PID, generation and cancellation. `ActionScanner` maps value snapshots into actions.
The nominal scan result budget is 300, but the menu traversal currently bypasses that budget:
large menus can produce many more candidates. Do not assume a global cap when measuring this path.

`ActionSearchWorker` prepares normalized character arrays once per data generation and performs
matching outside the MainActor. Ranking keeps the best 100 results without sorting every candidate.
`ActionOverlayView` builds highlights using character indices. Query/data generations reject stale
search responses. See [search pipeline](../action-search-pipeline.md) for the detailed contracts.

Query updates still wait 30 ms before starting a search. The old result list remains present until
commit; that guard does not itself prevent executing a previous query's selection. These remain
follow-up work, as do progressive result delivery and bounded AX menu traversal.

## Hint presentation

`HintOverlayWindow` now owns one `HintOverlayDrawingView`. It prepares CoreText glyphs and tracks
damaged regions rather than mounting one SwiftUI subtree per hint. Selection updates are immediate.
The cache stores drawing resources only; dismiss clears it. Window creation remains per activation.
See [hint rendering](../hint-rendering.md) for lifecycle, measurements, tests and known limitations.

The Action palette itself remains SwiftUI, including its existing appearance and scroll animations.
The renderer change does not alter AXPress, AXShowMenu, target resolution or scan freshness.
In particular, semantic activation alone does not make cached targets safe after scrolling.

## Measurement

[Source audit](../reviews/2026-09-05-performance-audit.md) distinguishes measured CPU work from AX IPC
and rendering. [Renderer measurements](../reviews/2026-09-06-hint-rendering-metrics.json) retain raw
samples and target-filtered Instruments statistics. Opt-in `PerformanceAuditTests` keep benchmark
noise outside the standard gate. `AccessibilityRealWorkloadHarnessTests` can measure real PID-bound
hints, actions, actions without menus and scroll scans when the test host has Accessibility access.
