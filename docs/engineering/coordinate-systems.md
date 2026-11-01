# Coordinate systems

> read_when: touching anything with a `CGPoint`/`CGRect` that crosses AX, CGEvent, NSScreen or NSWindow — cursor
> movement, clamping, overlays, Grid, hit-tests, multi-display.

## The two systems

```text
      Global "CG / AX"                         AppKit
 (0,0) ┌──────────────┐ x →            y ↑ ┌──────────────┐
       │   primary    │                    │   primary    │
   y ↓ │   display    │                    │   display    │
       └──────────────┘              (0,0) └──────────────┘ x →
```

| | Global (CG/AX) | AppKit |
|---|---|---|
| Origin | top-left of the **primary** display (the one with the menu bar in Displays settings) | bottom-left of the primary display |
| y grows | down | up |
| APIs | `CGEvent.location`, `CGEvent(mouseEventSource:…mouseCursorPosition:)`, `CGWarpMouseCursorPosition`, `CGDisplayBounds`, AX `AXPosition`/`AXFrame`, AX hit-test | `NSScreen.frame`/`visibleFrame`, `NSEvent.mouseLocation`, `NSWindow.frame`, `setFrame` |
| In Mouseless | `ScanRequest.desktop`, `TargetSnapshot.frame`, validated frames, everything posted to `MouseController` | `ScreenGeometry.screenFrames()`, overlay window frames, Grid configuration (today) |

Both share x. Converting a screen rect: `y_global = primary.maxY − rect.maxY` (and back the same way).
`ScreenGeometry.accessibilityFrame(for:primaryFrame:)` does exactly that; `accessibilityScreenFrames()` /
`accessibilityDesktopFrame()` give the converted screen list and union.

Points are in **points**, not pixels, in both systems. Backing scale matters only for drawing.

## Where Mouseless converts correctly

- **Scan requests** capture `ScreenGeometry.accessibilityScreenFrames()` → AX targets are clipped against global frames.
- **Hint and Scroll overlays:** one borderless window at the AppKit desktop union (`desktopFrame()`); the content
  view is flipped and places each AX rect via `localRect(rect, in: accessibilityDesktopFrame())`. Because both unions
  describe the same physical area, this is correct for every arrangement.
- **Validation and clicks** use AX frames from `TargetOperationResult.valid(frame:)` → center → `MouseController`.

## Where it is wrong today (Paket 03)

1. **Clamping.** `MouseController.moveTo` → `ScreenGeometry.clampToClosestScreen(point)` → `clamp(point, to:
   screenFrames())`, i.e. a **global** point clamped against **AppKit** frames. Only the primary display has the same
   rect in both systems. A display above the primary has negative global y but positive AppKit y → the cursor cannot
   reach it by keyboard or gets pulled to the wrong edge; a display below behaves inversely; displays of different
   height side by side are offset by the height difference. Hint/Action/Grid clicks pass through the same clamp.
2. **Grid.** `GridModeController.activate` uses `ScreenGeometry.activeScreen()` (correctly found with
   `NSEvent.mouseLocation`, AppKit) and stores `screen.frame` (AppKit) in `GridConfiguration`. `cellCenter` /
   `positionInCell` are computed from that frame and sent to `moveTo` as global points. Example from the review:
   MacBook 1512×982 primary + 2560×1440 external bottom-aligned → Grid target off by 458 pt.
3. **Grid window bootstrap** uses `NSScreen.main` (screen with the key window, not the one under the cursor) as its
   initial frame; corrected on `updateOverlay`, but don't copy the pattern.
4. **One window over the desktop union** for Hint/Scroll means large transparent areas on L-shaped layouts and one
   backing store across displays with different scale/HDR. Per-display windows are the planned fix.

Tests: `ScreenGeometryTests` cover the conversion with pure frame arrays (negative origins included) but not the
clamp-in-wrong-space bug. Write new geometry tests the same way — arrays of frames, no real `NSScreen`.

## Rules

- Name the space in variable names when it is not obvious (`axFrame`, `appKitFrame`, `globalPoint`).
- Never use `NSScreen.main` as "the current display"; use the screen under the cursor or the target's screen.
- Convert once at the boundary; keep one space inside a module.
- Planned: distinct wrapper types (`GlobalPoint`/`AppKitPoint`) so the compiler rejects mixing.
