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
- State is discarded only after the event adapter accepts the up event. Event creation failure is logged without
  coordinates or modifiers and leaves ownership intact for a later cleanup retry.

Hint/Grid completion performs an update to the selected point followed by an end at that point. Cancellation performs no
synthetic move; it releases at the last successfully posted point.

## Cleanup matrix

| Trigger | Runtime entry | Result for an active drag |
|---|---|---|
| Hint/Grid selection | delegate selection intent | `dragged(target)`, then exactly one `up(target)` |
| Escape or mode cancellation | mode exit/cancel delegate | exactly one `up(lastKnownPoint)` |
| Incompatible mode entry | `prepareForModeEntry()` | prior mode deactivated, then exactly one `up` |
| Mouseless disabled | `MouselessRuntime.stop(.appDisabled)` | tap/modes/timers stopped, then exactly one successful `up` |
| Event-tap creation failure | `start()` failure | interaction cancelled and released |
| Event-tap timeout/user disable | `reenableTapIfNeeded` | interaction released before tap re-enable |
| Event-tap invalidation | Mach-port invalidation callback | input quiesced; runtime performs full cache/UI drain |
| Accessibility revoked | AppDelegate AX observer | runtime stop completes before paused UI is shown |
| System sleep | workspace `willSleep` observer | interaction released; tap may resume after wake |
| Display change during a mode | `EventTapManager.displayConfigurationDidChange` | mode cancelled, its drag released (`displayReconfiguration`); command-layer drags continue |
| Application termination | `applicationWillTerminate` | synchronous runtime quiesce before process exit |
| Owner deinitialization | EventTapManager fallback | idempotent final cleanup retry |

Runtime terminal paths first disable the event tap and stop all producers, then converge on `InteractionSession.cleanup`.
If an up cannot be created, runtime remains failed/non-running and retains the session for a retry; repeated paths cannot
add another up after successful release.

## Verification

`InteractionSessionTests` specifies idempotence plus coordinate/modifier propagation through the public session interface.
`EventTapManagerTests` uses a recording event poster and fake mode/mouse adapters for Hint/Grid complete/cancel and every
lifecycle trigger above. These tests never post global events or move the real cursor.

Manual release QA remains required for macOS integration: drag in native and Electron apps, cancel, disable, sleep/wake,
and revoke Accessibility while dragging.
