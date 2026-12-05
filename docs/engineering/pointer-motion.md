# Pointer motion

> read_when: tuning keyboard pointer speed or acceleration, touching the motion clock, scroll ticks, click timing, or
> re-measuring 60/120-Hz behavior. Decision record: [ADR 0009](../decisions/0009-pointer-geometry-and-motion.md).

## Pipeline

```text
key down ──► movementVectors / scrollVectors          (EventTapManager+Routing / +Actions; tap callback stays O(1))
          └► startMotionIfNeeded: settings snapshot, fresh models, DisplayLinkFrameDriver.start(display under pointer)
display link frame ──► motionFrame(tick)               (EventTapManager+Motion)
   interval = targetTimestamp − previous target (first frame: one frame interval; capped at 50 ms)
   pointer: Σ vectors → normalize → PointerMotionModel.step → DisplayGeometry.step → mouseMoved | leftMouseDragged
   scroll:  Σ vectors → ScrollMotionModel.step (whole px + remainder) → scroll event (Scroll Mode: at target)
   pointer on another display? → driver.start(on: that display)
last key up ──► stopMotion: link invalidated — no wakeups while idle
```

## Speed curve (default "Pointer speed" 1,250 pt/s, acceleration on)

`v(t) = 500 pt/s` for `t ≤ 120 ms`, then `v(t) = 5000 − 4500·e^(−(t − 0.12)/0.4)`. Each frame moves `D(t+dt) − D(t)`
with `D` the closed-form integral (`PointerMotionProfile.distance`), so the sum over any frame sequence is `D(total)`.

| Hold | Speed (pt/s) | Travelled (pt) |
|---|---:|---:|
| 0.05 s | 500 | 25 |
| 0.12 s (tap) | 500 | 60 |
| 0.25 s | 1,749 | 211 |
| 0.50 s | 3,260 | 856 |
| 1.00 s | 4,501 | 2,859 |
| 1.50 s | 4,857 | 5,217 |

Width crossed: 1,512 pt (MacBook) in 0.68 s, 2,560 pt (5K at default scaling) in 0.93 s, 5,120 pt (5K at 1:1) in
1.48 s. Old engine: constant ~1,250 pt/s → 4.1 s for 5,120 pt, ≥ 20 pt per step.

- **Precision (⇧ held after entering the layer):** constant 0.1 × speed = 125 pt/s ≈ 1.04 pt per 120-Hz frame. Every
  point is reachable; releasing ⇧ restarts the ramp at 500 pt/s. ⇧ is tolerated in the layer by ADR 0008; drag
  events carry the drag modifiers captured at drag start, so a held ⇧ never leaks into them.
- **Acceleration off:** constant "Pointer speed" (the old behavior, now time-based).
- **Diagonals** are normalized; opposite keys cancel.
- **Why hold time:** macOS pointer acceleration scales gain with hand speed. Keys have no speed, only duration — the
  same proxy macOS Mouse Keys and Mouseless's scroll ramp use. 120 ms is longer than a tap and shorter than a
  deliberate hold; τ = 0.4 s keeps a half-second hold close to the old distance (856 vs 625 pt) while long holds
  get 4× faster.

## Scroll

`scrollSpeed × 125` px/s (= the old `× 2` px per 62.5-Hz tick), ramp after 0.3 s:
`1 + (1 − e^(−1.5 t))(scrollAccelerationMax − 1)`. Integrated like the pointer; fractional pixels carry over between
frames per axis, so slow speeds on 120 Hz do not round to zero. Signs and directions are unchanged ([roadmap](../roadmap.md#scroll-direction-semantics)).

## Clicks

`MouseClick(button, count 1…3, modifiers)` → down/up pairs with `mouseEventClickState` 1…count; buttons 4/5 set
`mouseEventButtonNumber`. Pairs are posted as one batch. Hint, Grid and Action: `mouseMoved` to the target, then the
click after `ClickPolicy.hoverLead` = 20 ms (one 60-Hz frame + margin for `mouseenter`/tracking areas). Command-layer
clicks happen at the current position immediately. Flags on moves are explicitly empty (the held activation key and
⇧ never reach the app's hover); clicks carry exactly their configured modifiers.

## Measurements

Apple M1 Pro, built-in 1512 × 982 display (120 Hz max), macOS 26.6.2, Release, `ENABLE_TESTABILITY=YES`, no coverage.
Opt-in tests: `PerformanceAuditTests.testMotionClockMeasurement`, `testPerDisplayHintOverlayMeasurement`
(`TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1`, command in [testing.md](testing.md)). 2026-11-01.

| Measurement | Result |
|---|---|
| Display link, 1 s hold | 120 frames, 120.0 fps, longest interval 8.33 ms |
| Distance, acceleration off | 1,250.0 pt/s (model: 1,250.0) |
| Distance, acceleration on, 1 s | 2,859.4 pt (model: 2,859.4) |
| Frames after the last key-up (0.5 s observed) | 0; link invalidated |
| 60 Hz vs 120 Hz vs every 5th frame dropped (model, `PointerMotionModelTests`) | identical to 1e-6 pt |
| Hint overlay update, 300 hints, 1 display (distribution + draw prep) | p50 0.48 ms, p95 1.26 ms |
| Same, 2 displays (one window each) | p50 1.01 ms, p95 1.85 ms |
| `HintOverlayDrawingView.update`, 300 hints (renderer itself, unchanged) | p50 0.12 ms, p95 0.13 ms |

Not measured: a 60-Hz external display's link (none attached; the deterministic model tests cover 60 Hz), real
`mouseMoved` delivery latency into other apps, the old union-window `showHints` path (no baseline run).

## Manual checks

Hover and tooltips, feel on 60/120 Hz and multi-display crossing need hardware: checklist in
[roadmap § Manual verification](../roadmap.md#manual-verification-on-real-hardware).
