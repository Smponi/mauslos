# Multi-Monitor

> read_when: touching cursor clamping, overlay windows, grid targeting, or anything that maps global AX/UI coordinates
> into on-screen UI. The coordinate rules themselves: [engineering/coordinate-systems.md](engineering/coordinate-systems.md).

Key files: `Core/ScreenGeometry.swift`, `Core/MouseController.swift`, `HintMode/HintOverlayWindow.swift`,
`GridMode/GridModeController.swift`, `GridMode/GridLayoutCache.swift`, `GridMode/GridOverlayWindow.swift`,
`ScrollMode/ScrollHighlightOverlay.swift`.

## Current behavior

- **Hint and Scroll overlays** are one borderless window over the AppKit desktop union; targets are placed relative to
  the AX desktop union, so labels/highlights land correctly on every display.
- **Scan requests** capture all displays in AX coordinates (`ScreenGeometry.accessibilityScreenFrames()`); targets
  outside every display are dropped.
- **Grid** targets the display under the cursor at activation (`ScreenGeometry.activeScreen()`), cached by exact
  local size in points × columns × rows. Moving to an equal-size display reuses the immutable layout with a new origin.
- **Cursor movement** keeps an "intended" point so repeated moves can cross gaps between displays, and clamps the
  warped point to the nearest display.

## Known issue: clamping and Grid mix coordinate systems (Paket 03)

`ScreenGeometry.clampToClosestScreen` clamps a **global (CG/AX, top-left)** point against **AppKit (bottom-left)**
`NSScreen.frame`s, and Grid computes `cellCenter` in AppKit space before warping it as a CG point. Both are only
equivalent on the primary display. Consequences on displays above/below the primary or with a different height:
the cursor cannot reach (or is pulled away from) those displays by keyboard, Grid clicks miss (458 pt in the review's
1512×982 + 2560×1440 example), and hint clicks there can be clamped to the wrong edge.
Plan and acceptance criteria: [release-1.0/03](release-1.0/03-multi-monitor-coordinates.md).

## Gotchas

- `NSScreen.main` is the screen with the key window, not the "current" display. `GridOverlayWindow` still uses it
  for its initial frame (corrected on update) — don't copy that.
- A window whose frame starts at a negative origin still gets local SwiftUI coordinates starting at `(0, 0)`.
- One union-sized window means large transparent areas on L-shaped layouts and a shared backing store across displays
  with different scale/HDR; per-display windows are planned.
- Tests should use pure frame arrays (`ScreenGeometryTests`) rather than real `NSScreen` instances.
