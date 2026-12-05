# 0009 · Pointer geometry and motion: typed spaces, display clock, real events

Status: Accepted · Date: 2026-11-01

> read_when: changing pointer coordinates, keyboard movement speed, the motion clock, synthesized mouse events, click
> timing, or scroll ticks.

## Context

Review 2026-10-31 (Paket 03, 05) found the pointer layer wrong on multiple displays and crude on one:

- Global (CG/AX, top-left) points were clamped against AppKit (bottom-left) screen frames; Grid computed cells in
  AppKit space and posted them as global points. Only the primary display was correct.
- Movement was `cursorSpeed` points per 16-ms `DispatchSourceTimer` tick on main (8 ms leeway): late ticks were slow
  ticks, 120 Hz was out of reach, diagonals √2 too fast, no acceleration, no precision.
- `CGWarpMouseCursorPosition` posts no `mouseMoved`: no hover, tooltips or web hover menus; a warp also suppresses
  local hardware events briefly. A `DispatchWorkItem` was cancelled and recreated every tick.
- Three copies of double/triple click code; single clicks without explicit click state; Grid waited 50 ms, Hint 0 ms.

## Decision

1. **The coordinate space is part of the type** (`Geometry/GlobalGeometry.swift`): `GlobalPoint`/`GlobalRect` vs
   `AppKitPoint`/`AppKitRect`; raw values enter via `init(global:)` / `init(appKit:)`. `DisplayGeometry` is the only
   converter and holds the display rules (`clamp`, edge-aware `step`, per-display `localRects`). Pointer APIs take
   `GlobalPoint` only. Names follow Apple's "global display coordinate space"; "AppKit" instead of "screen
   coordinates", which Apple uses for both.
2. **Per-display overlay windows** (`DisplayOverlayPool`) instead of one desktop-union window.
3. **Time-based motion model** (`PointerMotionModel`, pure): speed in pt/s from hold time — `0.4×` the "Pointer speed"
   for 120 ms, then `v = max − (max − start)·e^(−t/0.4 s)` up to `4×`. Hold time stands in for hand speed, the input
   of macOS pointer acceleration. Each frame moves `D(t + dt) − D(t)` with `D` the closed-form integral, so the path is
   identical at 60 Hz, 120 Hz and with dropped frames; `dt` capped at 50 ms after stalls; direction normalized.
   ⇧ = constant `0.1×` (≈ 1 pt per 120-Hz frame at default). Scroll keeps its old curve and signs, converted to
   px/s with a sub-pixel remainder (`ScrollMotionModel`).
4. **Display clock** (`FrameDriving` / `DisplayLinkFrameDriver`): `NSScreen.displayLink(target:selector:)` on the
   display under the pointer, `.common` run-loop mode, preferred rate = the display's maximum. Started by the first
   held motion key, stopped by the last release (zero idle wakeups), moved to the other display's link when the
   pointer crosses. A settings snapshot is taken at each hold start.
5. **Real events**: movement posts `.mouseMoved` (`.leftMouseDragged` through `InteractionSession` while dragging) at
   the HID tap with explicit empty flags and deltas. Warp only if event creation fails. `MouseController` tracks the
   last posted position for 250 ms instead of re-arming a work item.
6. **One click engine**: `MouseClick(button, count, modifiers)` → down/up pairs with click state 1…count, posted as one
   batch (never split, so no cancellation leaves a button down). `ClickPolicy.hoverLead` (20 ms): Hint, Grid and Action
   move first, then click after the lead, so hover handlers attach; command-layer clicks happen in place, no lead.

## Alternatives considered

- **Disciplined `CGPoint` naming** (status quo): failed in practice; the compiler cannot help.
- **`CGDisplayBounds`/`CGGetActiveDisplayList` as the geometry source**: global frames directly, but overlays need
  `NSScreen` anyway and the two lists would have to be joined by id. One snapshot from `NSScreen` + flip is simpler.
- **`CVDisplayLink`**: deprecated since macOS 15 and runs callbacks on its own thread (MainActor hop per frame).
- **Window-/view-bound display link on an overlay**: pauses while the window is hidden; there is no visible window
  during command-layer movement.
- **`DispatchSourceTimer` at 8 ms**: not vsync-aligned (beats against 120 Hz), and a fixed rate wastes power on 60-Hz
  displays.
- **Velocity-based acceleration (macOS IOHID curve)**: needs continuous input velocity; keys are binary.
- **Linear ramp**: reaches max abruptly; the exponential approach is smooth and bounded with one time constant.
- **Separate press duration for clicks (down … up)**: would need an async split of the pair and a cleanup path for a
  pending up; down/up back-to-back works for AppKit, Safari, Chromium and Electron. Revisit only with a failing app.

## Consequences

- Same feel on 60 and 120 Hz, faster across large displays, precise when needed; hover and tooltips react.
- Clicks after Hint/Grid/Action selection arrive 20 ms later (pointer moves immediately).
- Old `cursorSpeed` (pt/tick) becomes `pointerSpeed` (pt/s, ×62.5) via settings migration v3; acceleration on by
  default. Reduce Motion does not affect pointer movement — it is input, not animation.
- Main-thread work per frame: model step, one `CGEvent` allocation + post, a display lookup. Paket 06 (tap off main)
  can move the clock with the tap; the motion model and posting seams are thread-agnostic values.
- Posted `.leftMouseDragged` still passes Mouseless's own tap and invalidates hint preparation per frame (Paket 06).

## References

- [coordinate-systems.md](../engineering/coordinate-systems.md), [multi-monitor.md](../multi-monitor.md),
  [pointer-motion.md](../engineering/pointer-motion.md) (numbers, measurements)
- Paket [03](../release-1.0/03-multi-monitor-coordinates.md), [05](../release-1.0/05-cursor-motion-engine.md);
  performance audit 2026-09-05 § 120-Hz-Bewegung
- Apple: WWDC23 "What's new in AppKit" (`NSScreen.displayLink`), Quartz Event Services reference
