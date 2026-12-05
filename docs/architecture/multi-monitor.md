# Multi-Monitor

> read_when: touching cursor clamping, overlay windows, grid targeting, display changes, or anything that maps global
> AX/UI coordinates into on-screen UI. The coordinate rules themselves:
> [engineering/coordinate-systems.md](../engineering/coordinate-systems.md).

Key files: `Geometry/GlobalGeometry.swift`, `Geometry/DisplayGeometry.swift`, `Geometry/ScreenGeometry.swift`,
`Pointer/MouseController.swift`, `Engine/EventTapManager+Displays.swift`, `UI/Overlays/DisplayOverlayPool.swift`,
`Features/Hint/HintOverlayWindow.swift`, `Features/Grid/GridModeController.swift`, `Features/Grid/GridTypes.swift`,
`Features/Scroll/ScrollHighlightOverlay.swift`.

## Behavior

- **Pointer:** every position is a `GlobalPoint`. Absolute targets (hint, Grid, Action) are clamped onto the nearest
  display; keyboard movement steps across shared edges and corners and slides along edges that border nothing
  (`DisplayGeometry.step`). Displays above, below, left (negative origin), diagonal and of different heights are
  covered by `DisplayGeometryTests`.
- **Grid** targets the display under the cursor at activation (`ScreenGeometry.displayUnderCursor()`), computes cells
  in that display's local top-left space and converts each target once. Layouts are cached by exact local size ×
  columns × rows ([grid-layout-cache.md](grid-layout-cache.md)).
- **Hint, Action-hint and Scroll overlays** use one borderless, click-through window per display
  (`DisplayOverlayPool`, reused by display id). Each window draws only the targets touching its display, in local
  coordinates, with its own backing scale. A display without targets has its window ordered out. A target that
  straddles an edge is drawn by both windows.
- **Scan requests** capture all displays in global coordinates; targets outside every display are dropped.

## Display changes

`ScreenGeometry.current` is rebuilt lazily after `NSApplication.didChangeScreenParametersNotification` (plug, unplug,
resolution, arrangement, mirroring, clamshell). The event-tap manager observes the same notification while running:

- An active Hint, Grid, Action or Scroll mode is cancelled like Escape (`CleanupReason.displayReconfiguration`); a
  drag that mode started is released at its last point. Overlays, Grid layout and scanned frames belonged to the old
  arrangement.
- Command-layer movement continues; the next step uses the new geometry.
- Overlay pools reconcile on their next show: windows of vanished displays close, new displays get a window.
- With no display at all (clamshell transition), Grid activation cancels, clamping is a no-op and overlays show
  nothing; nothing force-unwraps a screen.

## Gotchas

- `NSScreen.main` is the screen with the key window, not the "current" display.
- `NSScreen.screens.first` is the primary display (AppKit origin, menu bar); `DisplayGeometry` relies on that order.
- A window at a negative AppKit origin still gets local coordinates starting at `(0, 0)`.
- Tests use `DisplayArrangement` / `DisplayGeometry(appKitFrames:)` fixtures rather than real `NSScreen` instances.

## Manual verification

Checklist (laptop + external display beside/above, mixed scale): [roadmap § Manual verification](../roadmap.md#manual-verification-on-real-hardware).
