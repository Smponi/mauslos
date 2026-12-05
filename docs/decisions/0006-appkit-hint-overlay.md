# 0006 · AppKit/CoreText drawing for the hint overlay, SwiftUI elsewhere

Status: Accepted · Date: 2026-09-06 (`d6c723a`)

## Context

The hint overlay originally mounted one SwiftUI view per target (up to 300). Preparing that view and its layout cost
~76 ms p50 for 300 hints and selection changes ~7 ms, on the main thread — which also runs the event tap
([0002](0002-session-event-tap-on-main.md)). Each such stall is typing latency for the whole system.

## Decision

`HintOverlayWindow` (shared by Hint and Action) owns one layer-backed `HintOverlayDrawingView`. `HintBadgeDrawing`
prepares CoreText lines and paths outside `draw(_:)`; a bounded cache (≤ 1,024 badge variants) keeps them; only dirty
regions repaint. SwiftUI remains the default for everything that is not a per-frame hot path: settings, setup guide,
Grid overlay, Action palette, Scroll labels (`HintLabel`), HUDs.

## Consequences

- Prepare + layout for 300 hints: ~3.4 ms p50 (CPU interval, excluding presentation); selection ~0.14 ms.
- More code to own (drawing, invalidation, appearance changes) and bitmap tests (`HintOverlayDrawingTests`).
- Still not a 120 Hz guarantee: measured render p95 exceeds 8.33 ms.
- Rule: hot-path overlays draw in AppKit; don't reintroduce per-target SwiftUI views there.

## References

- [hint-rendering.md](../architecture/hint-rendering.md) (measurements and method)
- `Features/Hint/HintOverlayWindow.swift`, `Features/Hint/HintOverlayDrawingView.swift`, `Features/Hint/HintBadgeDrawing.swift`
