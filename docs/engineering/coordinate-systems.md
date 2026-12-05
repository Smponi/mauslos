# Coordinate systems

> read_when: touching anything with a point or rect that crosses AX, CGEvent, NSScreen or NSWindow — cursor
> movement, clamping, overlays, Grid, hit-tests, multi-display.

## The two systems

```text
      Global (CG / AX)                         AppKit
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
| Swift type in Mouseless | `GlobalPoint`, `GlobalRect` | `AppKitPoint`, `AppKitRect` |

Both use points (not pixels) and share x. Converting a rect: `y_global = primaryHeight − rect.maxY`; a point:
`y_global = primaryHeight − y`. Backing scale matters only for drawing.

## The rule: the space is part of the type

`Geometry/GlobalGeometry.swift` defines the four wrappers. A raw `CGPoint`/`CGRect` becomes one only through a labelled
initializer that names the source's contract — `GlobalPoint(global: event.location)`, `GlobalRect(global: axFrame)`,
`AppKitPoint(appKit: NSEvent.mouseLocation)`. Converting **between** the spaces exists in exactly one type:
`DisplayGeometry` (`Geometry/DisplayGeometry.swift`), which knows the primary display's height.

- `MouseControlling`, `InteractionSession` (`DragMouseEvent.point`), the Hint/Grid delegates and
  `ScrollModeControlling.scrollTargetPoint` take `GlobalPoint` only. Passing AppKit coordinates does not compile.
- AX frames stay `CGRect` inside the scanner and its value types (`TargetSnapshot`, `HintableElement`); they are
  global by contract and are wrapped (`GlobalRect(global:)`) where they leave AX code for pointer or overlay code.
- `.cgPoint` / `.cgRect` unwrap only at the system API (`CGEvent`, `NSWindow.setFrame`, drawing).

## DisplayGeometry

An immutable, `Sendable` snapshot of all displays, primary first, each with its global frame, AppKit frame, id,
backing scale and maximum refresh rate. Pure — tests build it from frame fixtures (`DisplayGeometryTests`).

| Need | API |
|---|---|
| live snapshot | `ScreenGeometry.current` (cached; rebuilt lazily after `NSApplication.didChangeScreenParametersNotification`) |
| display under the cursor | `ScreenGeometry.displayUnderCursor()` (`NSEvent.mouseLocation` → `AppKitPoint`) |
| absolute target onto a display | `clamp(_:)` — nearest display, full frame (menu bar and notch area included) |
| relative pointer step | `step(from:by:)` — see below |
| convert | `globalPoint(_:)`, `appKitPoint(_:)`, `globalRect(_:)`, `appKitRect(_:)` |
| overlay content per display | `localRects(_:on:margin:)` → rects in the display's local top-left space |
| scan request clipping | `globalFrames` |

### Pointer steps across display edges

`step(from:by:)` behaves like a hardware mouse: a step that lands on any display stays there (shared edges and
corners are crossed); a step into the void slides along the edge of the display it started on. It never "jumps" to
whichever display happens to be nearest — the old unclamped "intended position" did. Sub-point seams (scaled modes)
up to `seamTolerance` (2 pt) still reach the neighbour. Clamping excludes the far edges (`maxX − 1`), so the hot spot
stays on a pixel of its display.

Menu bar and notch: macOS lets the cursor into both, so clamping uses the full frame. Grid covers the full frame too
(menu bar items are targets); cells under a notch are drawn but hidden by the hardware.

## Where each module converts

| Module | In | Out |
|---|---|---|
| Scan requests | `ScreenGeometry.accessibilityScreenFrames()` (= `current.globalFrames`) | AX targets clipped in global space |
| Hint / Action / Scroll overlays | AX rects (global) | `DisplayOverlayPool`: one window per display at its AppKit frame; content drawn at `display.frame.localRect(of:)` |
| Grid | `displayUnderCursor()` | `GridConfiguration` computes cells in the display's local top-left space and returns `GlobalPoint`s via `displayFrame.globalPoint(atLocal:)`; the window uses the display's AppKit frame |
| Clicks / validation | `TargetOperationResult.valid(frame:)` | `GlobalRect(global: frame).center` → `MouseController` |
| AppKit-only UI (HUD, Action panel, VIM pill, debug overlay) | `NSScreen` | AppKit frames only — no global coordinates involved |

## Rules

- Never use `NSScreen.main` as "the current display"; use `ScreenGeometry.displayUnderCursor()` or the target's
  display.
- Convert once at the boundary, through `DisplayGeometry`. If you need a new conversion, add it there with a fixture
  test.
- Name the space in variable names when a raw `CGRect` is unavoidable (`axFrame`, `appKitFrame`).
- Geometry tests use `DisplayGeometry(appKitFrames:)` / `DisplayArrangement` fixtures, never real `NSScreen`s.
