# Multi-Monitor

**Read when:** touching cursor clamping, overlay windows, grid targeting, or anything that maps global AX/UI coordinates into on-screen UI.

Key files: `Core/ScreenGeometry.swift`, `Core/MouseController.swift`, `HintMode/HintOverlayWindow.swift`,
`GridMode/GridModeController.swift`, `GridMode/GridLayoutCache.swift`, `GridMode/GridOverlayWindow.swift`,
`ScrollMode/ScrollHighlightOverlay.swift`.

---

## Coordinate Rules

- AX frames and mouse locations are global desktop coordinates.
- Full-desktop overlays must use the union of all `NSScreen.frame`s, then convert global rects into window-local rects.
- Single-monitor overlays (grid, action palette, debug HUD) should pick one target screen first, then render locally inside that screen's frame.

## Current Behavior

- Hint mode and scroll mode span the whole desktop, so labels/highlights can appear on any monitor.
- Grid mode targets the monitor under the cursor at activation time.
- Grid layouts are cached by exact local screen size in AppKit points plus columns and rows. A point-size change builds
  the matching geometry; moving to an equal-size monitor reuses the same immutable local layout and applies the new
  window origin.
- Cursor movement clamps to the nearest real display, while keeping an intended point so repeated movement can cross monitor gaps.

## Gotchas

- `NSScreen.main` is not a safe proxy for "current monitor" in a multi-display setup.
- A window whose frame starts at a negative origin still gets local SwiftUI coordinates starting at `(0, 0)`.
- Tests should prefer pure frame arrays over real `NSScreen` instances whenever possible.
