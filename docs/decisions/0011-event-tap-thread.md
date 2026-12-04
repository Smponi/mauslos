# 0011 · Event tap on its own thread, pure router, effects to main

Status: Accepted · Date: 2026-11-07 · Supersedes [ADR 0002](0002-session-event-tap-on-main.md)

## Context

An active `CGEventTap` sits in the input path of the whole login session: macOS holds every key press until the
callback answers. Under ADR 0002 the tap ran on the main run loop and routed through MainActor code, so every key
press in every app waited for Mouseless's main thread — SwiftUI settings, onboarding, the Action panel, overlay
construction, AX commits. The same filter also received scroll, button and drag events (up to ~120/s on a trackpad)
only to cancel the activation tap and invalidate hint preparation, and each of those re-armed a 200-ms `Task.sleep`.

Constraints: the decision must be synchronous (a C callback returns it); the project is Swift 5 mode with default
MainActor isolation; VIM (experimental, default off) is a MainActor state machine with timers and observers; the
hint/grid/scroll controllers, `InteractionSession`, `MouseController` and the motion engine are MainActor.

## Decision

1. **Pure router.** `InputRouter` (`Core/Input/InputRouter.swift`) is a nonisolated value state machine: mode,
   mode generation, `consumedKeyDowns`, `ActivationGestureDetector`, precision ⇧. It reads only a `RoutingSnapshot`
   of the settings (activation set + policy, tap threshold, mode switches, key map, click-config keys) and returns
   consume/pass plus effects. Same pipeline order as before: paired key-up/auto-repeat → activation tap → [VIM] →
   special mode → command layer → pass.
2. **Mutex, not an actor.** `InputRoutingCore` holds the router in a `Mutex`. The callback cannot `await`, and a
   custom-executor actor cannot be entered synchronously. The lock covers the pure routing step and the append to the
   effect queue only; main's rare snapshot/mode updates are the only contention (≈ hundreds of ns).
3. **Own thread.** `EventTapThread`: a `Thread` at `.userInteractive` that only runs a `CFRunLoop` for the tap
   sources. `EventTapHost` creates both taps disabled, waits once (bounded, 1 s) for the thread's run loop, enables
   them last, then the manager reports running. Stop disables + invalidates the ports and stops the run loop without
   waiting; `drain()` joins the thread (Invariant 7). The thread retains the tap context until it exits.
4. **Effects FIFO to main.** Each decision appends `StampedEffect`s (effect + router generation) to
   `InputEffectQueue`; the first append after a drain asks for one main hop. Main (`EventTapManager+Effects`)
   applies them in order: mode entries/exits, command actions (clicks, motion, drag toggle), mode keys for the
   Hint/Grid/Scroll controllers, precision, preparation invalidation, tap re-enable handling.
5. **State the next decision needs changes in the router at once.** Entering Hint from a bound key or a tap, Esc
   (and Scroll's Space/Enter), closing the command layer and key pairing never wait for main.
6. **Main → router: adopt with a generation check.** When main ends or changes a mode itself (target selected, zero
   hints, app switch, display change, sleep, VIM), the outermost mode function (`withModeTransaction`) reports the
   final mode; the router adopts it only if its generation still equals the one main last applied. Otherwise the
   router decided something newer whose effects are still queued, and those bring main back in line. Mode-bound
   effects (`commandAction`, `modeKey`) from an older generation are dropped.
7. **Mouse out of the filter.** A second, `.listenOnly` tap at the tail sees scroll, buttons and drags on the same
   thread. It cancels an armed activation tap (user events only; ordering by `CGEvent.timestamp`, unit-agnostic) and
   feeds `PreparationActivity`; only the first event of a burst queues `.invalidatePreparation`. A click inside the
   press–release window that is delivered after the release revokes the hints that tap opened (`lateMouseInput`).
   Key-downs the keyboard tap passes through feed the same burst, inside the decision's router lock (consumed keys,
   key-ups and modifier changes never count); this replaced the per-key `NSEvent` monitors. Entering a special mode
   ends the burst in the router's decision; mouse events older than that entry never revoke it.
8. **Own events are tagged** (`MouselessEventMarker`, `eventSourceUserData`). They never cancel the tap gesture; for
   preparation only own *scroll* counts (content moved). Own mouse-down/drag frames are ignored — otherwise a
   Hint-drag's own mouse-down revoked preparation, which cancels visible hints.
9. **Coalesced preparation.** One quiet timer in `HintPreparationController`: invalidation revokes at once (epochs,
   ticket) and only moves the deadline; preparation starts after 250 ms without invalidation, user input (mouse,
   passed key-downs) or AX content notification. AX notifications advance the epochs synchronously in the observer
   callback; content notifications share one main hop per burst (own `PreparationActivity`), context notifications
   one hop per main turn (`HintPreparationChangeInbox`).
10. **Tap disable cases.** Both re-enable the disabled tap and emit a signpost. `tapDisabledByTimeout` ends the active
    interaction (events may have passed unseen; drags are released); `tapDisabledByUserInput` keeps it. Secure Event
    Input still vetoes the tap gesture (`IsSecureEventInputEnabled`, called on the tap thread only when a tap
    completes).
11. **VIM keeps the main-run-loop tap.** While VIM is opted in, the same tap pair is installed on the main run loop and
    the main path (`handleEvent`) routes prefix → VIM → suffix synchronously, as before. Toggling VIM moves the tap
    pair; router state survives. With VIM off (default), no VIM code runs (Invariant 10).
12. **Motion stays on main.** The display link and motion frames read and write MainActor state (`movementVectors`,
    `InteractionSession`, `MouseController` position cache). Posting events would be thread-safe, the state is not.
    A main stall delays only Mouseless's *own* pointer, never another app's input; the closed-form motion model
    (ADR 0009, `dt` capped at 50 ms) bounds the catch-up. Moving it needs thread-safe drag/position ownership —
    left to Paket 10 if measurements under load ever show a need.

## Consequences

- Measured (Release, `PerformanceAuditTests.testTapDecisionLatencyUnderMainLoad`, main blocked in 100-ms slices):
  decision latency before p50 91.9 ms / p99 95.3 ms (ADR 0002 model: decision on main), after p50 0.002 ms / p99
  0.009 ms / max 0.019 ms. Effects still wait for main (p95 ≈ 100 ms under that load) — that is Mouseless's own UI,
  not other apps' input. Details: [input-pipeline.md](../engineering/input-pipeline.md).
- Race windows are explicit and tested (`InputPipelineRaceTests`): keys typed before main applies a mode entry reach
  the controller in order; a key decided for a mode main has just left is consumed and dropped (it was typed while
  that mode was still up — same as before for keys during hint validation).
- Settings reach the router as snapshots: on start, on `settingsDidChange`, and one coalesced refresh per main turn
  after any write to `UserDefaults.mouseless`. A key pressed in the same main turn as a settings write may still see
  the old snapshot.
- `start()` blocks main once for the thread handshake (normally well under a millisecond, bounded at 1 s).
- New `@unchecked Sendable` boxes, each justified in code: `TapPort` (CFMachPort), `EventTapThread`'s run-loop handle
  and source list. `EventTapMainRelay` keeps the existing MainActor weak-reference pattern.
- `KeyInput.character` comes from the event's own Unicode string (`keyboardGetUnicodeString`), not `NSEvent` — no
  AppKit on the tap thread.

## References

- `Core/Input/` (router, core, queue, context, host, thread, instrumentation), `Core/EventTapManager+Effects.swift`,
  `+ModeKeys`, `+Hosting`, `+Routing` (main path), `HintMode/HintPreparationController.swift`
- [ARCHITECTURE.md § Threading](../../ARCHITECTURE.md#3-threading-and-isolation), [Paket 06](../release-1.0/06-event-tap-threading.md)
- Apple: [Quartz Event Services](https://developer.apple.com/documentation/coregraphics/quartz-event-services),
  [CFRunLoop](https://developer.apple.com/documentation/corefoundation/cfrunloop)
