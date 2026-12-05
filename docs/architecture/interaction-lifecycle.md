# Interaction Session Lifecycle

> `read_when`: changing drag behavior, Hint/Grid selection, mode routing, event-tap failure handling, app disable,
> Accessibility permission handling, sleep, or termination.

## Ownership

`InteractionSession` is the sole owner of synthesized drag state. It runs on the MainActor and exposes three lifecycle
operations:

```swift
beginDrag(at:modifiers:)
updateDrag(to:)
endDrag(at:modifiers:)
```

Hint and Grid controllers do not retain drag state. They emit only movement, selection, or cancellation intent.
`EventTapManager` interprets that intent against the active interaction session. `SystemDragEventPoster` is the stateless
Core Graphics adapter; `MouseController` no longer decides whether movement is a warp or a drag event.

## Two kinds of keyboard drag

**Pick drag** (*Hint Mode (Drag)*, *Grid Mode (Drag)*) — the default way to drag:

1. `beginDragPick` — labels/grid appear, HUD "Drag: pick what to move". Nothing is pressed.
2. First selection = **source**: the pointer hovers it, a pulsing ring marks it (`DragSourceMarker`), the picker
   re-activates for the target (HUD "Now pick where to drop it"). Hint: `⌫` with nothing typed → pick the source again.
   Grid: the pointer stays on the source while cells are chosen.
3. Second selection = **target**: the mode exits and `DragGesturePlayer` plays the gesture on `gestureFrameDriver`
   (its own display link, independent of key-held motion; ADR 0009 — position is a function of elapsed time).

Why not press at the pointer and only pick the target (the old flow): the pointer usually rests on a toolbar or title
bar after the previous action, so the press grabbed the *window* and the whole window moved. And one
`leftMouseDragged` jump from source to target is not a drag to most apps.

The gesture (`DragGesturePolicy.standard`) gives every app family its cue:

| Phase | Duration | Why |
|---|---|---|
| hover on source (`mouseMoved`) | 40 ms | tracking areas, `:hover`, hover-revealed drag handles |
| press, hold still | 70 ms | long-press recognizers, Finder icon pickup |
| lift 8 pt toward the target | 50 ms | crosses AppKit (≈ 3 pt) and Chromium (4–5 px) drag thresholds |
| eased path, one dragged event per frame | 160–420 ms (grows with distance) | `draggingUpdated`, HTML `dragover`, list insertion marks |
| dwell on target, settle frame | 100 ms | drop-target highlight before release |
| release | next frame | |

Each phase starts on the frame that ends the previous one: a stalled main thread stretches the gesture but never
merges press, lift and release. The button is down only while the gesture plays (< 1 s); motion keys and Toggle Drag
are ignored meanwhile.

**Aborted gesture → back to the source.** Any terminal path during the gesture (`resetDragInteraction` from
`cancelActiveInteraction`/`quiesce`, display change) first posts one dragged frame back to the source, then the normal
`cleanup` releases there: an aborted drag drops the item where it came from instead of half-way.

**Live drag** (*Toggle Drag*): presses at the pointer, motion keys carry it (dragged frames from the motion loop),
pressing again releases. HUD "Holding the mouse button" + ring at the origin. For drop zones that only appear once a
drag started (some web uploaders), which a pick drag cannot label in advance.

## Event invariants

An accepted session emits:

```text
leftMouseDown(start, begin modifiers)
leftMouseDragged(point, begin modifiers) *
leftMouseUp(final point, end modifiers)
```

- At most one session is active.
- Repeated `beginDrag` is a no-op: no second down, and the active session keeps its original point and modifiers.
- `updateDrag` without a session is a no-op. Successful updates become the last known cleanup point.
- `endDrag` without a session and repeated `endDrag` calls are no-ops.
- Cleanup is idempotent and releases at the last known point with the last owned modifiers.
- Like hardware, every down/dragged/up carries `mouseEventClickState` 1; dragged events carry the motion since the
  previous frame in `mouseEventDeltaX/Y` (`DragMouseEvent.delta`).
- State is discarded only after the event adapter accepts the up event. Event creation failure is logged without
  coordinates or modifiers and leaves ownership intact for a later cleanup retry.

Hint/Grid completion performs an update to the selected point followed by an end at that point. Cancellation performs no
synthetic move; it releases at the last successfully posted point.

## Cleanup matrix

| Trigger | Runtime entry | Result for an active drag |
|---|---|---|
| Pick drag: source/target selection | delegate selection intent | nothing pressed while picking; gesture: `down(source)`, dragged path, exactly one `up(target)` |
| Escape or mode cancellation | mode exit/cancel delegate | picking: nothing posted; live drag: exactly one `up(lastKnownPoint)` |
| Any terminal path below while a gesture plays | `resetDragInteraction()` | `dragged(source)`, then exactly one `up(source)` |
| Incompatible mode entry | `prepareForModeEntry()` | prior mode deactivated, then exactly one `up` |
| Mouseless disabled | `MouselessRuntime.stop(.appDisabled)` | tap/modes/timers stopped, then exactly one successful `up` |
| Event-tap creation failure | `start()` failure | interaction cancelled and released |
| Event-tap timeout/user disable | `reenableTapIfNeeded` | interaction released before tap re-enable |
| Event-tap invalidation | Mach-port invalidation callback | input quiesced; runtime performs full cache/UI drain |
| Accessibility revoked | AppDelegate AX observer | runtime stop completes before paused UI is shown |
| System sleep | workspace `willSleep` observer | interaction released; tap may resume after wake |
| Display change during a mode, pick or gesture | `EventTapManager.displayConfigurationDidChange` | mode/pick cancelled, gesture returns to source and releases (`displayReconfiguration`); command-layer drags continue |
| Application termination | `applicationWillTerminate` | synchronous runtime quiesce before process exit |
| Owner deinitialization | EventTapManager fallback | idempotent final cleanup retry |

Runtime terminal paths first disable the event tap and stop all producers, then converge on `InteractionSession.cleanup`.
If an up cannot be created, runtime remains failed/non-running and retains the session for a retry; repeated paths cannot
add another up after successful release.

## Verification

`InteractionSessionTests` specifies idempotence plus coordinate/modifier propagation through the public session interface.
`DragGesturePlayerTests` pins the gesture shape (one press/release, lift past threshold, frame-rate independence,
stalls never merge phases). `KeyboardDragTests` drives pick drag, live drag and every abort trigger on a manual frame
clock.
`EventTapManagerTests` uses a recording event poster and fake mode/mouse adapters for Hint/Grid complete/cancel and every
lifecycle trigger above. These tests never post global events or move the real cursor.

Manual release QA remains required for macOS integration: drag in native and Electron apps, cancel, disable, sleep/wake,
and revoke Accessibility while dragging.
