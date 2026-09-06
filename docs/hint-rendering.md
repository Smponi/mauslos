# Hint overlay rendering

> read_when: changing Hint/Action presentation, debugging redraw artifacts, measuring overlay latency

Hint and Action share `HintOverlayWindow`. Since 2026-09-06 it owns one layer-backed
`HintOverlayDrawingView`; the overlay no longer mounts a SwiftUI tree for each target.
Hint Mode retains one hidden window and prepares its drawing resources while idle; Action Mode reuses one hint
window across scan batches. See [preparation and streaming](hint-preparation-and-action-streaming.md).

## Rendering and lifecycle

`showHints` converts the current value snapshot into local drawing items on the MainActor.
`HintBadgeDrawing` prepares CoreText lines, rounded paths, colors and optional drag symbols.
Text layout is outside `draw(_:)`. A bounded dictionary retains at most 1,024 badge variants per window,
keyed by hint, typed prefix, style and scale. It contains no AX handles or executable targets.
Effective appearance changes rebuild these resources. Hint deactivation hides the window while preserving resources;
terminal dismiss clears input, items and cache and closes it.

Selection changes invalidate the old and new badge bounds, including shadows and drag markers.
Drawing respects AppKit's dirty regions and repaints overlapping items in source order. Reordering or
changing membership invalidates every old/new item footprint. Identical presentation requests schedule no redraw.
Text selections retain the target-sized highlight; context-menu labels retain their separate style.
Coordinates support negative desktop origins; invalid frames are discarded.

Selection is immediate: the former 150-ms implicit size/padding/shadow animation is removed.
The window remains transparent, passive and mouse-through. Accessibility scanning, target validation,
click dispatch and keyboard handling remain in their existing controllers.
`HintLabel` remains SwiftUI for Scroll Mode and the settings preview; it is not used by this overlay.

## Measurements

Apple M1 Pro, 16 GiB, macOS 26.6.2, Xcode 26.6; Release, coverage disabled, serial XCTest.
Direct CPU A/B: original view copied into the test target, 20 samples after one warm-up.
CPU p50 is the upper middle sample; p95 is nearest rank. These intervals exclude visible rendering.

| 300 hints, CPU interval | Legacy p50 / p95 | Native p50 / p95 |
|---|---:|---:|
| Prepare view and synchronous layout | 75.76 / 77.06 ms | 3.42 / 3.62 ms |
| Change selection and synchronous layout | 6.70 / 7.34 ms | 0.14 / 0.16 ms |

A separate full bitmap draw into a 3,024 × 1,964 buffer takes 20.21 / 20.94 ms
(p50 / p95, allocation excluded). Preparation is therefore not equivalent to a completed frame.

Actual visible-window Animation Hitches recordings use 300 hints and 180 selection changes,
with at least 33 ms between changes. Only target-process top-level updates and their matching
render rows are included, joined by display and swap ID. Trace p50 uses the arithmetic median.

| Instruments interval | Legacy p50 / p95 / max | Native p50 / p95 / max |
|---|---:|---:|
| Target update | 2.13 / 2.50 / 30.33 ms | 3.28 / 6.79 / 180.30 ms |
| Matching render | 44.81 / 51.63 / 81.50 ms | 9.08 / 11.14 / 15.62 ms |

The recordings contain 121 legacy versus 178 native top-level updates, and 121 versus 68 target hitches.
These are counts from separate short recordings, not comparable percentages or a production hitch rate.
The update interval is worse in this run; it includes work absent from the preparation microbenchmark.
Native rendering moves drawing work into AppKit and removes continuous selection animation. The result
is a pipeline tradeoff, not proof that every stage became cheaper.

**120 Hz is not yet achieved reliably:** 8.33 ms remains the frame budget, the native render p95 exceeds it,
and the trace includes substantial update outliers. Instruments intervals are neither pure GPU execution
nor measured photon latency. These tests also exclude Xcode/Obsidian AX latency, energy and long-term RSS.

[Raw samples and trace statistics](reviews/2026-09-06-hint-rendering-metrics.json).
[Full audit and remaining priorities](reviews/2026-09-05-performance-audit.md).

## Verification and reproduction

`HintOverlayDrawingTests` covers prefix filtering, negative desktop origin, text selection, clear/dismiss,
unchanged input, moving/removing targets and overlapping paint order. Bitmap snapshots verify pixels;
real passive test windows provide AppKit invalidation semantics.

Run CPU measurements with `TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1` and the Release test command
in the audit, selecting `testHintLayoutMeasurements` and `testNativeHintDrawingMeasurements`.
Optionally set `TEST_RUNNER_MOUSELESS_AUDIT_IMAGE_DIR` to an existing directory for PNG inspection.
For visible traces, select `testVisibleHintTrace`, set a unique
`TEST_RUNNER_MOUSELESS_AUDIT_TRACE_READY_PATH`, attach Animation Hitches to the PID written there,
and create `<ready-path>.start` only after `xctrace --notify-tracing-started` fires.
Do not treat system-wide render rows as application results.

Final local gate: strict SwiftLint 0 violations in 117 files; SwiftFormat 0/118 files to change;
Debug build successful; 182 tests passed, 7 opt-in tests skipped, 0 failures.
The separate Release A/B and visible-trace run passed all 3 selected measurement tests.
Generated badge PNGs were inspected for glyph orientation, legibility and colors.
Internal documentation links and `git diff --check` passed. No real foreign-app latency claim follows from this gate.
