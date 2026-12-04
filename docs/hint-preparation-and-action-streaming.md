# Hint preparation and Action streaming

> read_when: changing Hint activation, speculative AX work, Action result delivery or target execution

## Hint activation

The runtime starts `HintPreparationController` with the event tap. AX notifications of the frontmost app
(window/layout/value/selection/focus/destroyed), app activation, mouse buttons/dragging, scroll, key-downs that reach an
app, display/Space changes, sleep/wake and settings changes (including turning Hint Mode on) revoke its current ticket.
After 250 ms of quiet — no invalidation, no user input and no content notification — it observes the frontmost
application and discovers candidates on the existing AX serial executor.

Invalidation is coalesced (Paket 06, [ADR 0011](decisions/0011-event-tap-thread.md)): every invalidation revokes the
ticket at once (epochs), but only one quiet timer exists at a time; later invalidations just move its deadline.

User input never hops to main per event. The event-tap thread records mouse input and every key-down it passes
through to an app (or to Mouseless's own windows) in `PreparationActivity` (a `Mutex`), inside the routing lock; only
the first event of a burst queues one `invalidatePreparation` effect, and the quiet timer closes the burst. 1,000
scroll events or a typed paragraph therefore cost one main hop and at most one preparation. Keys Mouseless consumes
(Hint/Grid/Scroll Mode, bound command-layer keys, VIM), key-ups and modifier changes never count: a hint letter must
not revoke the interaction it belongs to. Mouseless's own events (`MouselessEventMarker`) count only when they scroll;
its own clicks and drag frames do not (a Hint-drag's own mouse-down must not cancel it). Entering a special mode ends
the input burst in the router's own decision (and again when main pauses preparation), so the first mouse event or
passed key decided after the entry revokes again (and closes visible hints), even if a burst was open before and main
has not applied the entry yet. A mouse event whose timestamp is older than the event that entered the mode (the mouse
tap can deliver late) never revokes it. While Hint Mode is off, a quiet wait that finishes prepares nothing.

AX notifications revoke synchronously in the observer callback, every one of them (both epochs for context changes,
the preparation epoch for content). Only the main hop is coalesced (`HintPreparationChangeInbox`): content
notifications (value/layout/selection/focused element/destroyed) have their own burst — a second
`PreparationActivity`, never the event tap's — so a flood costs one hop, and later notifications only move the quiet
deadline. Context notifications are never swallowed: all that arrive before main runs share one hop, which delivers
`context` if any of them was one (it closes an active interaction). The content burst stays open while preparation is
paused or Hint Mode is off; `resume()` and turning Hint Mode on invalidate, and the next quiet wait closes it. No
preparation is retained if observer registration fails. Other active modes pause speculative work.
There is no periodic full-tree scan. Disable/termination stops monitors, cancels work and drains the executor.

`PreparedHintScan` exposes only an opaque UUID and a value preview. Live AX handles stay inside the scanner. One
preparation retains its PID, settings, desktop, focused window, window list and candidates, for at most 30 seconds of
activation eligibility. The preview prepares the native overlay while hidden; it never authorizes a click or becomes
visible without a refresh. Hiding preserves drawing resources; runtime shutdown closes the window and clears them.

Activation pauses background work and checks the ticket against current PID/settings/desktop/window identity. It
batch-reads each retained candidate's current geometry, visibility, enabled state and semantic identity, then hit-tests
its new center against that exact AX node or a bounded parent chain. Fresh snapshots receive new target UUIDs. Any
mismatch falls back to full discovery. Two revisions separate prepared discovery from the active interaction.
Every notification revokes the prepared candidates. Value/layout/selection/focused-element/destroyed-element
notifications leave an already-visible hint set and its typed prefix intact. Window changes, window move/resize,
menus, app switches and shutdown also revoke the interaction revision synchronously; the first user input of a burst
(mouse, scroll, passed key-down) revokes it on its main hop.
These context changes prevent late scan or validation results from committing and close active hints.
If content changes during prepared refresh, activation falls back to discovery. The native overlay appears only
after a fresh pass. Ordinary content changes after presentation do not reshuffle codes or dismiss the overlay;
selection still validates the exact node's current attributes, geometry and hit-test before clicking. A removed,
moved, disabled or replaced target fails validation rather than clicking its old coordinates.

This does not prove completeness when an application silently adds new elements without notifications: retained
candidates can remain valid while an unreported new candidate is missing until invalidation or the 30-second expiry.
Occluded or otherwise unresolvable candidates reject the preparation and can make the fallback slower than a cold
scan. No universal instant-latency guarantee follows from the optimization.

## Target authority and click behavior

The scanner retains exact nodes for at most four scan/refresh sessions; cumulative Action updates share one session.
A screen operation requires the exact registered snapshot UUID and values, matching current role/subrole, identifier
and label, a visible/enabled target, expected-frame tolerance, and a hit-test resolving to that same node. Same-label
replacement handles cannot inherit authority. A provider reusing one AX identity for semantically identical content
cannot be distinguished beyond the observed attributes. Menu commands still resolve their breadcrumb and use AX actions.
Missing labels and identifiers are valid for icon-only controls: equality of their optional values is checked, but
non-empty text is not required. Authority comes from the registered node and fresh hit-test, not from a label alone.

Action UI results now use `.validate` followed by a mouse move and left-click (Enter) or right-click (Shift+Enter) at
the returned frame center. This matches Hint's screen interaction, including outline rows where AXPress can select a
row without opening its file. Unsupported or stale validation produces no click; menu failure never retries as a mouse
click. Hint, Grid and Action share one click policy (ADR 0009): move (a real `mouseMoved`), then click after the
20 ms hover lead.
The Action overlay is a nonactivating `NSPanel` that becomes key, never main, without activating Mouseless. Its native
`NSTextField` owns query editing; the event tap passes keyboard events through. The hosting view accepts the first mouse
click. The target application is captured before showing the panel and remains active; dismissal releases keyboard
focus before execution. See [native input](../mouseless/ActionMode/ActionMode.md#native-text-input).

A rendered result's click closure captures its immutable item and query. At execution it resolves the item's current
index and uses the normal validated selection path. It never carries a positional index across streamed updates.
Removed/replaced items and clicks from a previous query do nothing. Tests reproduce the former wrong-target dispatch
when a menu result arrives ahead of an already-rendered UI result, and cover replacement at the same row index.
Xcode's file navigator behavior still needs live integration verification; regression tests use recording mouse adapters.

Every new SystemAXNode configures a 100 ms AX messaging timeout. Cancellation/deadlines are checked between calls and
again before effects. This is a per-call timeout, not a hard end-to-end latency bound or an automatic retry policy.
The transport counters measure read/operation calls and attributes, excluding handle-local timeout configuration.

## Action streaming

Action activation opens the search field immediately and starts `scanUpdates`. Traversal publishes its first useful
target immediately, then cumulative snapshots after 32 additional raw targets or 40 ms when another target arrives.
The final snapshot marks `isComplete`. A one-slot newest-value stream bounds queued snapshots. No extra AX worker is
created. The consumer owns cancellation and joins the producer on drain, including non-cooperative in-flight work.
PID and generation guards apply to every partial snapshot and to failure presentation.

Each batch replaces the search index using the current query. Production query scheduling has no fixed 30 ms delay.
Already-found matches remain selectable while discovery continues; the footer shows progress. Hint codes and target
UUIDs remain stable for surviving candidates within a scan. Selection follows target identity across batches. A new
query immediately revokes the previous match selection; removed targets cannot be executed while replacement search
runs. Errors stop the loading indicator while preserving already-published results, which still require validation.

Opening Action Mode with an empty query does not highlight the automatically selected screen target, including while
results stream in. Hint labels remain available. A search or explicit arrow/Tab navigation enables selection highlighting;
clearing the query resets it. This avoids tinting a large first target blue before the user has chosen what to find.

## Reproduction and measurements

Run the regular test gate plus the opt-in measurements:

```sh
TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 xcodebuild test -scheme mouseless -configuration Release \
  -enableCodeCoverage NO -destination 'platform=macOS' -parallel-testing-enabled NO \
  -only-testing:mouselessTests/HintPreparationTests \
  -only-testing:mouselessTests/HintPreparationLifecycleTests \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
```

2026-09-06, Release arm64, 5,001 fixture nodes / 100 buttons, 30 samples after one warmup. No cross-process AX IPC.
Raw samples: [metrics](reviews/2026-09-06-hint-preparation-metrics.json). Nearest-rank p95:

| Interval | Median | p95 | Maximum |
|---|---:|---:|---:|
| Baseline activation scanner path | 8.58 ms | 9.90 ms | 10.06 ms |
| Prepared activation scanner path | 0.82 ms | 0.92 ms | 0.94 ms |
| Current cold activation through AppKit submission | 12.82 ms | 15.25 ms | 19.70 ms |
| Current prepared activation through AppKit submission | 1.71 ms | 12.93 ms | 14.66 ms |

Activation batches: 5,001 → 100; counted transport calls: 5,003 → 204; requested attributes: 60,012 → 1,100.
Discovery is moved to idle time, not eliminated. The scanner measurements exclude renderer work. The AppKit comparison
uses the current controller, a new cold window versus a prepared hidden window, and ends after `orderFrontRegardless`
submission. It includes controller scheduling, matching and layout, but not compositor presentation or physical pixels.
The tails explicitly do not establish an 8.33 ms / 120 Hz guarantee. No Xcode/Obsidian or real-IPC latency is claimed.

`HintActivation` signposts expose requested/submitted events and a duration with a prepared-path flag. Existing scan
and search signposts remain. Logs carry timings/counts only, never query text or UI content.

## 2026-09-07 regression checks

The prior implementation cancelled an active Hint session on any observer event, and rejected every icon-only target
without a label or identifier even when the registered node and hit-test were unchanged. Before the fix,
`HintPreparationLifecycleTests/testContentNotificationKeepsVisibleHintsSelectable` and
`TargetSelectionRegressionTests/testUnlabelledCloseButtonCanBeClickedThroughHintAndAction` failed through the real
controller/scanner path. The latter covers both nil and empty labels in Hint and Action Mode.

Regression coverage also checks window-change cancellation, content changes during pending validation, parent-chain
hits, replacement rejection, disabled/moved targets, and VIM secure-focus invalidation. These tests use fixture AX
transport, own AppKit windows and recording mouse/delegate adapters. They do not establish a live Xcode/Codex UI result.
