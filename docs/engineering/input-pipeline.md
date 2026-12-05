# Input pipeline: tap thread, router, effects

> read_when: touching `Input/`, the event-tap callbacks, routing order, mode entry/exit glue, tap lifecycle,
> or anything that could make a key press wait; measuring typing latency.

Decision record: [ADR 0011](../decisions/0011-event-tap-thread.md). Architecture overview:
[ARCHITECTURE.md § 3–4](../../ARCHITECTURE.md#3-threading-and-isolation).

## Who runs where

| Thread | Code | May touch |
|---|---|---|
| `com.phil.mouseless.event-tap` (QoS userInteractive) | `EventTapContext` callbacks → `InputRoutingCore.route` / `noteMouse` | router state (under its `Mutex`), `PreparationActivity` (mouse + passed key-downs), effect queue, `CGEvent` fields, signposts. **No** AppKit, `UserSettings`, controllers, AX, logging through `Logger`. |
| main (MainActor) | `EventTapManager` (+`Effects`, `+ModeKeys`, `+Modes`, `+Motion`, `+Hosting`), controllers, display link | everything MainActor; the router only through `update` / `adopt` / `start` / `stop` |
| main, VIM opted in | same tap pair on the main run loop; `handleEvent` = prefix → VIM → suffix, effects drained before returning | as before ADR 0011 |

## One key press

```text
tap thread                                   main
──────────                                   ────
CGEvent → KeyInput (keycode, flags, repeat,
          character from the event, timestamp)
lock router ─ route ─ append effects ─ unlock
return consume / pass  ◄── the app gets its key now
first effect since last drain → one main hop ──► drainInputEffects: apply FIFO
                                                  mode change? reconcile → router.adopt
```

The lock is held for the pure routing step (a few µs at most) and the append. Nothing in it allocates except the
effect arrays' amortized growth.

## Generations: how main and router stay in step

- Every mode change bumps the router's `generation` and every effect carries the generation it was decided in.
- Main records the generation of the mode it is in (`appliedGeneration`). Mode entries/exits from the router always
  apply; `commandAction` and `modeKey` apply only in their own generation.
- Main's own mode changes run inside `withModeTransaction`; at the outermost end, `reconcileRouterMode` asks the
  router to `adopt` the final mode. Adoption succeeds only if the router's generation is still `appliedGeneration`.

| Race | What happens | Test |
|---|---|---|
| Keys typed before main applies "enter Hint" | router is already in Hint: keys consumed, `modeKey` effects queued after `entered`; main activates, then feeds them in order | `InputPipelineRaceTests.testKeysTypedBeforeMainEntersHintModeReachTheHintFilterInOrder` |
| Main ends Hint (selection, zero hints, app switch, display change) while keys are queued | router adopts `inactive` at once; next key passes; queued Hint keys are dropped | `…testKeyDecidedForHintModeIsDroppedWhenMainEndedItFirst`, `…testMainEndsModeOnDisplayChangeWhileRouterStillThinksHint` |
| Main exits a mode the router already left and re-entered elsewhere | adoption rejected; queued effects bring main to the router's mode | `…testMainExitLosesAgainstNewerRouterDecisionAndConverges` |
| Paired key-up after the mode changed, before main saw it | router-only state: consumed | `…testPairedKeyUpIsConsumedBeforeMainSawTheModeChange` |
| Click inside a tap window, delivered by the mouse tap after the release | `lateMouseInput` exit of the hints that tap opened | `InputRouterTests.testClickInsideTheWindowDeliveredAfterReleaseRevokesHints`, `…testLateClickFromTheMouseTapRevokesTapHints` |
| Stop with effects queued | queue discarded; nothing applies after quiesce | `…testStopDiscardsQueuedEffects` |

Known window: a key decided for a mode main is just leaving is consumed and dropped (it was typed while that mode was
still on screen). Type-ahead into a *starting* hint scan is on the [roadmap](../roadmap.md#hint-feedback-and-type-ahead).

## Click echo (Grid)

After a Grid left click main calls `InputRoutingCore.armClickEcho(interval: NSEvent.doubleClickInterval, remaining:)`.
While `InputRouter.clickEcho` is armed, the step right after key-up pairing (`routeClickEcho`) decides: a `Space`
key-down (no repeat) inside the window, in `.inactive`/`.command`, is consumed, paired in `consumedKeyDowns` and
emits `.clickEcho`; main posts the next click of the same multi-click (`MouseClick.echoed`: click state 2, then 3)
and the window restarts like a mouse's. Any other key-down, a late `Space`, user mouse input (`noteMouse`), a tap
disable or `stop` ends it (`.clickEchoEnded`) and the event routes as if there were no echo. flagsChanged and key-ups
keep it. Time is the router's `now` (no timer); main's `ClickEchoFeedback` only shows the countdown.

## Mouse

Listen-only tap, same thread. User events cancel an armed activation tap (timestamps: an event older than the press
does not). `PreparationActivity.record()` returns true only for the first event of a burst; that one queues
`.invalidatePreparation`. Mouseless's own events (`MouselessEventMarker`) never cancel the gesture and revoke
preparation only when they scroll. A routing step that enters a special mode ends the burst inside the same lock
(`endInputBurstOnModeEntry`), so the first input decided after the entry revokes before main has even paused
preparation; events older than the entering event (`InputRouter.modeEntryTimestamp`, `predatesModeEntry`) never
revoke the interaction.

## Keyboard input and hint preparation

A key-down whose final decision is pass-through (it reaches an app, or Mouseless's own Action panel / Settings window:
the session tap sees those too) feeds the same `PreparationActivity` burst as mouse input, inside the decision's router
lock (`InputRoutingCore.notePassedKeyDown`), so the effect lands in decision order and the tap path stays at one router
lock per event. Cost per passed key-down: one uncontended `Mutex` and one monotonic clock read; consumed keys, key-ups
and `flagsChanged` add only a comparison. On the main-hosted path (VIM) `routePrefix` records only for a final
decision and `routeSuffix` runs only after VIM let the key through, so keys VIM consumes never count. This replaced the
per-key `NSEvent` global/local key-down monitors, which woke main on every key system-wide. Tests:
`KeyboardPreparationInvalidationTests`.

## Measurements

`PerformanceAuditTests.testTapDecisionLatencyUnderMainLoad` (opt-in, [testing guide](testing.md)) plays the tap thread
on a background thread and calls the real keyboard callback while main is blocked in 100-ms slices with 2-ms
breathers. "Before" routes the same events through `DispatchQueue.main.sync` → `handleEvent` (the ADR 0002 model).

Release, Apple-silicon MacBook Pro, 2026-11-07:

| | n | p50 | p95 | p99 | max |
|---|---|---|---|---|---|
| Decision, before (on main) | 100 | 91.9 ms | 94.4 ms | 95.3 ms | 95.3 ms |
| Decision, after (tap thread) | 2000 | 0.0021 ms | 0.0047 ms | 0.0091 ms | 0.019 ms |
| Effect latency after (decision → applied on main) | 39 batches | 0.014 ms | 99.9 ms | 99.96 ms | 99.96 ms |

Effects wait for main by design (they are Mouseless's own UI and pointer). With `MOUSELESS_AUDIT_ASSERT_CONTRACTS=1` the
test asserts decision p99 < 1 ms.

### Real measurement with Instruments (needs you at the keyboard)

1. Build Release, grant Accessibility to that build (ad-hoc signing: re-grant after every build, ADR 0004), run it.
2. Instruments → *os_signpost* (or Points of Interest + Logging) → record `mouseless`, subsystem `com.phil.mouseless`,
   category `InputPipeline`.
3. While recording: type in TextEdit; open Settings, the setup guide and the Action panel; show hints repeatedly;
   scroll in Safari.
4. Read the `Tap Callback` interval durations (goal p99 < 1 ms) and the `Effects Applied` events' `latency_us`. Slow
   callbacks (> 5 ms) also appear as `Slow event-tap callback` warnings in Console.

## Tap lifecycle

`EventTapHost.start`: create keyboard filter + mouse listen-only tap (disabled) → invalidation callbacks → sources →
thread handshake (≤ 1 s, once) → enable both → manager reports running. `stop`: disable + invalidate both, stop the
run loop, return. `drain`: await thread exit. A failed start rolls back both taps. `tapDisabledByTimeout`: re-enable +
cancel the interaction; `tapDisabledByUserInput`: re-enable, keep the mode. Mach-port invalidation by the system →
`EventTapMainRelay` → `quiesce` → `MouselessRuntime.stop(.eventTapFailure)`.

## Rules

- The callback path never waits for main, never calls AX, never touches AppKit or `UserSettings` (Invariants 1, 6, 14).
- New routing state goes into `InputRouter`; new settings it needs go into `RoutingSnapshot` and its `init(settings:)`.
- Main never mutates router state directly — only `update`, `adopt`, `start`, `stop` (tests also use `modify`).
- A new main-initiated mode change must run inside `withModeTransaction` so the router learns the final mode.
