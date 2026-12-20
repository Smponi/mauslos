# Architecture

> read_when: any change that crosses a module boundary — routing, modes, Accessibility scanning, overlays, settings,
> permissions, runtime lifecycle, threading.

This document explains how Mauslos works, why it is built this way, and what you must not break. Subsystem contracts with more depth are linked per section; decisions are recorded in
[docs/decisions/](docs/decisions/README.md); vocabulary in the [glossary](docs/engineering/glossary.md).

## 1. The problem in one paragraph

Mauslos sits between the keyboard and every other app. It must (a) see every key press system-wide and decide in
microseconds whether to swallow it, (b) understand what is clickable in *another* process's UI, and (c) synthesize
mouse input that macOS treats as real. Each of those is a macOS system seam with sharp edges:

| Seam | API | Sharp edge |
|---|---|---|
| Keyboard in | `CGEventTap` | An active tap sits in the input path of the whole session. Slow callback = laggy typing everywhere; macOS disables slow taps. |
| UI understanding | `AXUIElement` | Synchronous cross-process IPC. The target app often answers on its own main thread; it can stall or die mid-call. |
| Mouse out | `CGEvent.post` (`mouseMoved`, clicks, drags, scroll) at the HID tap | Global coordinates (top-left origin) differ from AppKit's (bottom-left). A lost mouse-up leaves a button stuck. |

Almost every architectural choice below exists to contain one of these edges.

## 2. System overview

```mermaid
flowchart LR
    subgraph App["Mauslos.app (menu bar, LSUIElement)"]
        AD["AppDelegate<br/>menu bar · permission + sleep observers · setup guide"]
        RT["MauslosRuntime<br/>start · stop · quiesce · drain"]
        PF["PermissionFlow"]
        ETM["Tap thread: InputRouter<br/>EventTapManager (main): effects + mode glue"]
        Modes["Hint · Grid · Action · Scroll<br/>(+ VIM, opt-in)"]
        IS["InteractionSession<br/>drag owner"]
        MC["MouseController"]
        AXR["AccessibilityRuntime.shared<br/>AccessibilityScanner actor + observer"]
        US["UserSettings.shared"]
    end
    KB(("Keyboard")) -->|CGEventTap| ETM
    AD --> RT --> ETM
    AD --> PF --> RT
    ETM --> Modes
    Modes -->|ScanRequest| AXR
    AXR -->|AX IPC| Target(("Frontmost app"))
    AXR -->|ScanSnapshot values| Modes
    ETM --> IS --> Sys(("macOS<br/>HID event stream"))
    ETM --> MC --> Sys
    US -.read live.-> ETM & Modes & MC
```

**Code tour order:** `App/AppDelegate.swift` → `App/MauslosRuntime.swift` → `Engine/EventTapManager.swift` →
`Input/InputRouter.swift` → `Engine/EventTapManager+Effects.swift` → `Features/Hint/HintModeDelegate.swift` → `Accessibility/AccessibilityScanner.swift`
→ `Accessibility/AccessibilityScanner+TargetResolution.swift`.

## 3. Threading and isolation

The app target compiles with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (Swift 5 language mode). Anything without
an explicit annotation runs on the main actor. Off-main work is opt-in: the event-tap thread ([ADR
0011](docs/decisions/0011-event-tap-thread.md)) and two actors with custom serial executors.

```mermaid
flowchart TB
    subgraph TapT["Thread com.smponi.mauslos.event-tap (.userInteractive, own CFRunLoop)"]
        direction TB
        KT["keyboard tap (.defaultTap, keys + flags)<br/>KeyInput → InputRoutingCore.route → consume/pass<br/>passed key-down → PreparationActivity"]
        MT["mouse tap (.listenOnly: scroll, buttons, drags)<br/>noteMouse → gesture cancel · PreparationActivity"]
        RC["InputRoutingCore: Mutex&lt;InputRouter&gt;<br/>mode · generation · consumedKeyDowns · tap gesture"]
        KT --> RC
        MT --> RC
    end
    subgraph Main["Main thread / MainActor (default for all app code)"]
        direction TB
        Eff["EventTapManager.drainInputEffects<br/>apply effects FIFO · reconcile → router.adopt"]
        Tick["NSScreen display link (only while a motion key is held)<br/>movement + scroll frames"]
        Ctl["mode controllers · overlays · InteractionSession<br/>MouseController · UserSettings"]
        Co["LatestScanCoordinator · HintPreparationController<br/>LatestActionSearchCoordinator · PermissionFlow · MauslosRuntime"]
        Obs["AXObserver run-loop sources<br/>(added to main run loop, default mode)"]
    end
    subgraph AXQ["DispatchSerialQueue com.smponi.mauslos.accessibility (.userInitiated)"]
        Scan["AccessibilityScanner actor<br/>SystemAccessibilityTransport · SystemAXNode"]
        Ob2["SystemAccessibilityObserver actor<br/>(setup / teardown)"]
    end
    subgraph SQ["DispatchSerialQueue com.smponi.mauslos.action-search"]
        W["ActionSearchWorker actor"]
    end
    RC -- "InputEffectQueue (StampedEffect FIFO, one hop per burst)" --> Eff
    Eff -- "update(snapshot) · adopt(mode, generation)" --> RC
    Co -- "await scan / perform (values in, values out)" --> Scan
    Co -- "await search" --> W
    Obs -- "value-only change signal (coalesced: one hop per content burst / main turn)" --> Co
    Shared["Cross-thread value state:<br/>router Mutex · InputEffectQueue · PreparationActivity · HintPreparationEpoch (Mutex)<br/>HintPreparationChangeInbox (Mutex) · SecureFocusStateStore (lock) · EventTapMainRelay (→ main)"]
    Obs -.-> Shared
    RC -.-> Shared
```

What runs where, and why:

- **Event taps on their own thread.** `EventTapHost` installs a keyboard filter and a listen-only mouse tap on
  `EventTapThread`'s run loop. The keyboard callback copies the event into a `KeyInput` and asks the pure router
  (`InputRouter` behind a `Mutex`) — no main hop, no AppKit, no settings read. Measured with main blocked in 100-ms
  slices: decision p99 0.009 ms (was ≈ 95 ms on main) — [input-pipeline.md](docs/engineering/input-pipeline.md).
  Effects (mode changes, controller keys, clicks, motion) go FIFO to main; main may be late, other apps' keys are not.
  While experimental VIM is opted in, the same tap pair runs on the main run loop instead (VIM is a MainActor state
  machine that decides inside the pipeline).
- **Accessibility on one serial executor.** `AccessibilityScanner` and `SystemAccessibilityObserver` are actors whose
  `unownedExecutor` is the same `DispatchSerialQueue`. Blocking AX IPC therefore never touches the main thread or
  Swift's cooperative pool, and all live AX handles have exactly one owner
  ([ADR 0003](docs/decisions/0003-ax-actor-custom-executor.md)). One exception: AX calls on Mauslos's **own**
  process (hints over the setup guide or Settings) are not IPC — AppKit answers them in-process on the calling
  thread — so `OwnProcessAXRouting` runs them on main, synchronously.
- **AX notifications arrive on the main run loop.** Observers are registered on the AX executor, but their run-loop
  source is added to `CFRunLoopGetMain()` in `.defaultMode`. The callback does no AX work: it emits a value-only
  `AccessibilityChange` and advances an epoch. (In `.defaultMode`, delivery pauses while Mauslos's own UI tracks
  a menu or resize.)
- **Search off main.** `ActionSearchWorker` owns the normalized index on its own serial executor.
- **Clocks on main.** Movement/scroll frames from a display link on the display under the pointer, only while a
  motion key is held ([ADR 0009](docs/decisions/0009-pointer-geometry-and-motion.md)); they stay on main because the
  motion and drag state is MainActor, and a main stall delays only Mauslos's own pointer (ADR 0011 § 12). Also on
  main: Scroll Mode revalidation (2 s), the 20-ms hover lead before Hint/Grid/Action clicks, the 250-ms preparation
  quiet timer.

Rules that follow: no AX on main or on the tap thread; nothing on the tap path waits for main; anything shared with a
C callback or the tap thread is a lock-protected value, never a live object.

## 4. Event routing

`InputRouter.route` (`Input/InputRouter.swift`, on the tap thread) is a fixed pipeline. The first stage that
decides wins; every stage changes router state at once and queues effects for main
(`EventTapManager+Effects`/`+ModeKeys`). The main-hosted path (VIM on, tests) is `EventTapManager.handleEvent`:
same router, VIM between prefix and suffix, effects drained before it returns.

```mermaid
flowchart TD
    E["CGEvent"] --> R{"running?"}
    R -- no --> P1["pass"]
    R -- yes --> D{"tapDisabledBy<br/>Timeout / UserInput?"}
    D -- yes --> RE["re-enable tap · reset tap gesture<br/>timeout: end interaction · pass"]
    D -- no --> PK{"key-up / auto-repeat of a<br/>key-down the layer consumed?"}
    PK -- yes --> C0["consume (stop that key's motion)"]
    PK -- no --> TG{"flagsChanged completes<br/>an activation tap?"}
    TG -- "yes, inactive/command" --> TH["enter hint mode · pass"]
    TG -- "yes, hint" --> TX["exit hint mode · consume"]
    TG -- no --> V{"VIM opted in and<br/>no special mode?"}
    V -- "consume / mode entry" --> C1["consume"]
    V -- continue --> S{"mode"}
    S -- hint --> H["Esc cancel · ⌫ · hint chars<br/>consume ALL key events"]
    S -- grid --> G["move keys (cell selected) · Esc · ⌫ · grid keys<br/>consume"]
    S -- scroll --> SC["Esc/Space/Enter exit · j k h l d u G gg · hint chars<br/>consume"]
    S -- action --> PT["passThrough<br/>(nonactivating panel owns focus)"]
    S -- "inactive / command" --> CL["updateCommandLayer:<br/>entry rule opens · in-layer rule keeps"]
    CL --> CM{"command and<br/>key-down bound?"}
    CM -- yes --> A["remember key · handleKeyDown(MouseAction)<br/>consume"]
    CM -- no --> P2["pass"]
```

Things that surprise newcomers:

- **The command layer is a state with two rules** ([ADR 0008](docs/decisions/0008-activation-model.md),
  `Engine/EventTapManager+Activation.swift`). From `.inactive`, `ActivationModifierSet.allowsEntry` opens it: under the
  default `exact` policy only the configured ⇧⌃⌥⌘ may be held (Caps Lock, Fn, numeric pad ignored), on the configured
  side (default **right ⌥**, checked via `NX_DEVICE*` bits). In `.command`, `allowsStaying` keeps it open while an
  extra ⇧ is added (precision) and closes it — stopping motion — when ⌘, ⌃, a foreign ⌥ or the other side
  of a configured key appears, or the keys are released. `superset` is the expert policy with the pre-v2 behavior.
- **Tap vs hold.** `ActivationGestureDetector` (pure value type, injected clock) arms on the exact entry and fires
  when every modifier is released within `activationTapThreshold` (default 220 ms) with nothing in between. Any
  key-down, mouse button/scroll, foreign modifier or tap re-enable cancels; Secure Event Input vetoes. A tap opens
  hint mode; a second tap closes it.
- **Key-down/key-up pairing.** Consumed key-downs live in `consumedKeyDowns` (`KeyCodeSet`); their key-ups and
  auto-repeats are consumed even after the modifier is released or the mode changed (so `F` never types into the
  hint filter and the Action panel never sees a stray key-up). Key-ups of presses the app saw pass.
- **Click echo.** After a Grid left click the router consumes `Space` for one system double-click interval and
  main posts the next click state (double, then triple) at the same spot; any other key-down or user mouse input ends
  it and passes ([input pipeline](docs/engineering/input-pipeline.md#click-echo-grid)).
- **Unbound keys pass even while the modifier is held**, so `⌥`-shortcuts of other apps still work if their key is
  not bound in Mauslos.
- **Click configs win over actions.** In command mode, `modeClickConfig.normalMode[keyCode]` (defaults: Space, Q →
  left click; E → right click) is consulted before the bound action — but only for keys that are also bound.
- **Mouse events never enter the filter.** A separate listen-only tap on the same thread cancels an armed activation
  tap (user events only, ordered by event timestamps) and records activity for coalesced preparation revocation; it
  never changes or delays an event. Passed key-downs record into the same burst from the keyboard decision
  ([ADR 0011](docs/decisions/0011-event-tap-thread.md)).
- **Router first, main follows.** Mode changes decided by a key (bound mode key, tap, Esc, Scroll's Space/Enter,
  layer closing) happen in the router immediately; main applies the matching effect later. Mode changes that start on
  main (selection, zero hints, app switch, display change, sleep, VIM) are adopted by the router through a generation
  check; effects decided for a mode main has already left are dropped ([input-pipeline.md](docs/engineering/input-pipeline.md)).
- **Tap timeout recovery.** macOS sends `tapDisabledByTimeout` when a callback is too slow, `tapDisabledByUserInput`
  when user input disabled it. Both re-enable the tap and emit a signpost; a timeout also ends the active interaction
  (releasing any drag), user-input keeps it.
- **Mach-port invalidation** (tap destroyed by the system) goes through `EventTapMainRelay` → `quiesce` →
  `onUnexpectedStop` → `MauslosRuntime.stop(.eventTapFailure)`.

### Mode state machine

```mermaid
stateDiagram-v2
    [*] --> inactive
    inactive --> command: entry rule (exactly the activation keys)
    command --> inactive: released / ⌘ ⌃ or other side added
    inactive --> hint: activation tap
    command --> hint: activation tap
    hint --> inactive: activation tap
    command --> hint: hintMode key
    command --> grid: gridMode key
    command --> action: actionMode key
    command --> scroll: scrollMode key
    hint --> inactive: target selected / Esc / zero targets / app switch
    grid --> inactive: click / Esc
    action --> inactive: execute / Esc / focus lost
    scroll --> inactive: Esc / Space / Enter / stale target / app switch
```

Entering any special mode calls `prepareForModeEntry()`, which deactivates the previous mode, releases any active
drag (`cleanup(.incompatibleModeChange)`) and pauses hint preparation. Drag variants (`hintModeDrag`, `gridModeDrag`) press
nothing: they start a *drag pick* (`DragPick`) — first selection = source, second = target — and then play a
`DragGesturePlayer` gesture on its own display clock (`EventTapManager+Drag.swift`,
[interaction-lifecycle.md](docs/architecture/interaction-lifecycle.md)). Exiting Grid or Hint resumes hint preparation.

## 5. Accessibility layer

The strongest part of the codebase. Contract: [docs/architecture/accessibility-scanning.md](docs/architecture/accessibility-scanning.md).

### 5.1 Shape

```text
MainActor                                   AX executor (serial)
─────────                                   ────────────────────
WorkspaceApplicationProviding  ──once──►  RunningApplicationSnapshot (pid, bundle id)
ScanRequestFactory.make        ──────────► ScanRequest  (pid, desktop frames, scope, limits,
                                                         generation, 2 s deadline)
LatestScanCoordinator.start    ──await──► AccessibilityScanner.scan / scanUpdates
                                            └─ SystemAccessibilityTransport (AXUIElement*)
                               ◄─values── ScanSnapshot { [TargetSnapshot], metrics, isComplete }
commit only if pid + generation + task still current
```

- **`AccessibilityTransport` protocol** abstracts every AX operation (`application(pid:)`, `snapshot(of:using:)`,
  hit-test, actions, windows, focus). Production uses `SystemAccessibilityTransport`; tests use in-memory fixtures
  (`FixtureAXTransport`, `MutableAXFixture`). That is why the scanner has deterministic tests without a foreign
  process.
- **`SystemAXNode`** retains one `AXUIElement` and is deliberately non-`Sendable`. Its initializer calls
  `AXUIElementSetMessagingTimeout(element, 0.1)` — **per handle, because child elements do not inherit the
  application element's timeout.** A hung target costs ~100 ms per call instead of the much longer system default. This is a per-call bound, not an
  end-to-end deadline; the 2-s request deadline and checkpoints cover the rest.
- **Batch reads.** One `AXUIElementCopyMultipleAttributeValues` per visited node. `AXAttributePlan` selects only the
  attributes the operation needs (1–14 instead of a fixed 19) —
  [attribute profiles](docs/architecture/accessibility-attribute-profiles.md).
- **Scopes:** `.hints`, `.actions(includeMenuBar:includeSystemMenu:)`, `.scrollAreas`. Limits from
  `ScanRequestFactory`: Hint/Action depth = `hintScanningDepth` (default 30), max 300 results; Scroll depth 25, max
  50; every request has a 2-second deadline.
- **Traversal** prefers `AXVisibleChildren` (an explicitly empty list stops descent), walks frameless containers,
  rejects cycles, treats Chromium wrapper depth specially inside `AXWebArea`, clips to the captured desktop,
  deduplicates and assigns hint codes after traversal ([visible traversal](docs/architecture/ax-visible-traversal.md)).

### 5.2 Latest wins

`LatestScanCoordinator` (MainActor) owns a generation counter. `start` increments it, cancels the previous task,
builds a request stamped with that generation and only commits if task, PID and generation still match when the
result arrives. Cancellation cannot interrupt an AX call already in flight (no system primitive exists); it stops at
the next checkpoint and, more importantly, removes the commit capability immediately.

### 5.3 Snapshots are observations, not capabilities

A `TargetSnapshot` holds PID, role, optional identifier/label, frame and presentation data — never a handle. Before
any effect, the mode sends a `TargetOperationRequest` (`.validate`, `.press`, `.showMenu`) with a 1-second deadline.
The scanner looks up the exact registered node (retained for at most four scan sessions), re-reads its attributes,
checks role/identifier/label and frame tolerance, hit-tests the new center and requires the same node (or a bounded
parent chain). Mismatch → `.staleTarget`, and nothing is clicked. Click points come from the **freshly validated
frame**.

### 5.4 Hint lifecycle: key press to click

```mermaid
sequenceDiagram
    autonumber
    participant K as Keyboard
    participant T as EventTapManager (main)
    participant H as HintModeController (main)
    participant P as HintPreparationController (main)
    participant S as AccessibilityScanner (AX queue)
    participant A as Frontmost app
    participant M as MouseController (main)
    Note over P,S: idle: 250 ms of quiet (coalesced invalidation),<br/>pre-scan frontmost app, keep a PreparedHintScan ticket (≤ 30 s)
    K->>T: tap right ⌥ (flagsChanged down/up) — or hold + F
    T->>H: enterHintMode → activate()
    H->>P: pause(); scan(request)
    P->>S: refresh prepared candidates (or full discovery)
    S->>A: batch attribute reads + hit-tests
    S-->>P: ScanSnapshot (values)
    P-->>H: commit if epoch + generation current
    H->>H: zero targets → FeedbackHUD + cancel
    H->>H: HintOverlay.showHints (one window per display)
    K->>T: label chars
    T->>H: handleChar → HintMatcher exact match
    H->>S: perform(.validate, deadline 1 s)
    S->>A: re-read node, hit-test center
    S-->>H: .valid(frame) | .staleTarget
    H->>T: hintModeDidSelectElement(center)
    T->>M: moveTo(center) · post .hintTargetSelected · click
    T->>T: exitHintMode → resume preparation
```

Preparation ([contract](docs/architecture/hint-preparation-and-action-streaming.md)): AX notifications of the frontmost app
(window, layout, value, selection, focus, destroyed), app activation, mouse buttons, scroll, key-downs that reach an
app, display/Space change, sleep/wake and settings changes **revoke** the current ticket (keys Mauslos consumes do
not); 250 ms of quiet (no invalidation, no user input, no content notification; coalesced, one timer) starts a new
pre-scan. Epochs (`HintPreparationEpoch`, a `Mutex<UInt64>`) let an observer callback revoke commit authority
synchronously, for every notification, before its coalesced MainActor hop runs (`HintPreparationChangeInbox`). A ticket never authorizes a click; activation always refreshes the
retained nodes and falls back to discovery on any mismatch.

Action Mode streams instead: it shows the palette immediately and receives cumulative snapshots (first target, then
every 32 targets or 40 ms) via `scanUpdates`. Screen results execute as `.validate` + synthesized click; menu
results use `AXPress`/`AXShowMenu` ([Action Mode contract](docs/architecture/action-mode.md)).

### 5.5 Electron/Chromium

With "Enable Electron App Support" (default **on**), the first scan of each `(pid, bundle id)` sets
`AXManualAccessibility = true` **and** `AXEnhancedUserInterface = true` on the application element. They are never
reset. `AXEnhancedUserInterface` is the VoiceOver signal; Chromium apps can get slower and window managers can
misbehave while it is set ([roadmap](docs/roadmap.md#hint-feedback-and-type-ahead),
[electron-accessibility.md](docs/architecture/electron-accessibility.md)).

## 6. Runtime lifecycle

`MauslosRuntime` (`App/MauslosRuntime.swift`) is the only owner of "Mauslos is on". `AppDelegate` only
translates application events into runtime calls. Contract: [docs/architecture/runtime-lifecycle.md](docs/architecture/runtime-lifecycle.md).

```mermaid
stateDiagram-v2
    [*] --> disabled
    disabled --> starting: start()
    starting --> running: tap created + enabled, presentation shown
    starting --> disabled: tap creation failed → rollback (quiesce + drain)
    running --> stopping: stop(reason)
    stopping --> disabled: quiesce done, drain joined
    stopping --> failed: drag release failed (mouse-up not posted)
    failed --> stopping: stop() retry
```

- **Start is transactional:** new generation → `makeInput()` (a fresh `EventTapManager`) → `start()` creates the
  tap pair disabled, starts the tap thread (one bounded handshake), enables the taps last, starts hint preparation →
  presentation → `running`. Any failure rolls back to `disabled`.
- **Stop has two phases.** *Quiesce* (synchronous, before the first `await`): disable and invalidate the taps, stop the router (queued effects
  discarded) and the tap thread's run loop, cancel
  delayed effects, clear vectors and timers, deactivate every mode, deactivate VIM, then
  `InteractionSession.cleanup` (one mouse-up if dragging), hide presentation. *Drain* (async): join every captured
  task, the tap thread's exit and observer teardown on the AX executor. Only then `disabled`.
- **Concurrent stops join** one stop task. A generation counter makes callbacks from an older generation inert.
- **Termination** (`applicationWillTerminate`) runs only the synchronous quiesce — the app cannot await there.
- **Sleep** (`NSWorkspace.willSleepNotification`) cancels the active interaction and invalidates preparation; the
  tap stays installed.
- **Permission revoked** (`com.apple.AXEnabledChanged`, `AXIsProcessTrusted() == false`) → `stop(.accessibilityPermissionRevoked)`
  → setup guide opens on the Accessibility step. Re-grant restarts automatically unless the user paused Mauslos.
- **`PermissionFlow`** (`App/PermissionFlow.swift`) decides "may we run": polls trust every second **only while the
  setup window is visible**, starts the runtime as soon as trust appears, and shows Input Monitoring /
  `tccutil reset` help only after two consecutive tap failures despite trust. No relaunch path exists
  ([permissions.md](docs/architecture/permissions.md)).
- **Drag safety** ([interaction-lifecycle.md](docs/architecture/interaction-lifecycle.md)): `InteractionSession` is the only
  module that posts drag events. Every terminal path ends in `cleanup`, which posts exactly one `leftMouseUp` at the
  last posted point; if the event cannot be created, ownership is kept so a retry can release it.

## 7. Coordinates

Two systems, one bug class. Guide: [docs/engineering/coordinate-systems.md](docs/engineering/coordinate-systems.md).

| System | Origin | y | Used by |
|---|---|---|---|
| Global "CG/AX" | top-left of primary display | down | `GlobalPoint`/`GlobalRect`: `CGEvent.location`, posted events, AX frames, `ScanRequest.desktop` |
| AppKit | bottom-left of primary display | up | `AppKitPoint`/`AppKitRect`: `NSScreen.frame`, `NSEvent.mouseLocation`, `NSWindow.frame` |

The space is part of the type (`Geometry/GlobalGeometry.swift`); `DisplayGeometry` is the only converter and holds the
pure display rules: `clamp` (absolute targets → nearest display), `step` (relative movement crosses shared edges and
corners, slides along edges that border nothing), `localRects` (overlay content per display).
`ScreenGeometry.current` caches the snapshot until `didChangeScreenParametersNotification`.
Grid computes cells in the target display's local top-left space and converts once. Hint, Action-hint and Scroll
overlays use one window per display (`DisplayOverlayPool`). A display change cancels an active mode
(`EventTapManager+Displays`). Details: [multi-monitor.md](docs/architecture/multi-monitor.md).

## 8. Input synthesis: movement, clicks, scroll

Decisions and alternatives: [ADR 0009](docs/decisions/0009-pointer-geometry-and-motion.md); curve and measurements:
[pointer-motion.md](docs/engineering/pointer-motion.md).

- **Movement** (`Engine/EventTapManager+Motion.swift`, `Pointer/PointerMotionModel.swift`): key down stores a unit vector
  per key code and starts `DisplayLinkFrameDriver` on the display under the pointer; the last key-up stops it (no
  idle wakeups). Each frame sums the vectors, normalizes them, and `PointerMotionModel` turns the elapsed time into
  points: 0.4× "Pointer speed" (default 1,250 pt/s) for 120 ms, then an exponential approach to 4×; ⇧ held = 0.1×
  constant. Displacement is `D(t + dt) − D(t)` of the closed-form integral, so 60 Hz, 120 Hz and dropped frames travel
  the same path; `dt` is capped at 50 ms. A settings snapshot is taken per hold. Steps go through
  `DisplayGeometry.step`; the clock follows the pointer to another display's link. `MouseController` posts
  `.mouseMoved` (hover, tooltips), or `InteractionSession.updateDrag` posts `.leftMouseDragged` during a drag.
- **Clicks** (`Pointer/MouseEvents.swift`): one engine, `MouseClick(button, count, modifiers)` → down/up pairs with click
  state 1…count, posted as one batch. Hint, Grid and Action move first and click after `ClickPolicy.hoverLead`
  (20 ms) so hover handlers see the pointer; command-layer clicks happen in place.
- **Scroll:** pixel-unit `CGEvent(scrollWheelEvent2Source:)` per frame from `ScrollMotionModel`: `scrollSpeed × 125`
  px/s (the old 2 px/tick at 62.5 Hz), the same exponential ramp after 0.3 s up to `scrollAccelerationMax`, sub-pixel
  remainder carried between frames. Scroll Mode posts at the validated target midpoint, bursts for `d`/`u` (±500 px)
  and `G`/`gg` (±50,000 px).
- **Sign convention (inconsistent, [roadmap](docs/roadmap.md#scroll-direction-semantics)):** Scroll Mode
  treats positive `dy` as "up" (`k` = +1, `u` = +500, `gg` = +50,000). The `MouseAction.scrollUp` vector is
  `dy −1`. Settings → Keys compensates by listing `.scrollDown` under "Scroll Up". The default `B` key is bound
  to `.scrollUp` (label "Scroll Up") and posts the same sign as Scroll Mode's `j` ("down"). Which direction content
  actually moves with natural scrolling on/off is **unverified** live.

## 9. Settings

`Settings/UserSettings.swift` — `class UserSettings: ObservableObject, SettingsProviding`, singleton `UserSettings.shared`.

- **Persistence:** scalar settings are `@AppStorage(…, store: .mauslos)` properties. `UserDefaults.mauslos` is
  `.standard` (domain `com.smponi.mauslos`) in the app and a private suite in the test host (`App/LaunchContext.swift`,
  [ADR 0010](docs/decisions/0010-ci-gate-and-test-hermeticity.md)); lint forbids the standard store in app code. Structured settings are JSON blobs: `keyMapping` (`[UInt16: MouseAction]`, physical key
  codes, several keys per action), `modeClickConfigData`, `vimModeConfigData` (through `VIMModeConfigStoring`).
  Activation: `activationModifierFlags` (generic mask) + `activationModifierSide`, plus `activationMatchPolicy`,
  `tapActivationShowsHints`, `activationTapThreshold`. These are `@Published` mirrors saved by explicit
  `update…`/`assign…`/`reset…` methods; key-map edits are pure functions in `KeyMapEditor`.
- **Migration:** `SettingsMigration.run` executes at the start of `UserSettings.init`, keyed by
  `settingsMigrationVersion` (current 4). v1: `showDebugOverlay = false` if never set; for existing installs mark
  `onboardingCompleted` and add `F`/`G`/`S` mode bindings only where the key and the action are both unused.
  v2 (ADR 0008): stored plain ⌥ → right ⌥, other choices kept (`side = either`), legacy `selectedModifier` folded
  in, one-time `activationChangeNotice` for finished setups. v3 (ADR 0009): stored `cursorSpeed` (pt/tick) →
  `pointerSpeed` (pt/s, ×62.5). v4: the four movement bindings move from `Y U I O` to `H J K L` together, only when
  all four are untouched and `H J K L` are free. Never log inside the migration: `Logger` reads
  `UserSettings.shared`, which is still initializing (recursive `dispatch_once` crash).
- **Key labels** follow the active layout: `KeyCodeHelper.character(for:in:)` translates through
  `KeyboardLayout` (UCKeyTranslate on `TISCopyCurrentKeyboardLayoutInputSource`), cached by
  `KeyboardLayoutMonitor`, which refreshes on `kTISNotifySelectedKeyboardInputSourceChanged`.
- **Change propagation — three channels:** SwiftUI observes the object; hot paths read properties live on next use;
  two notifications reach the runtime: `.vimSettingsChanged` → `MauslosRuntime.settingsDidChange()` (VIM
  controller reconcile + hint preparation invalidation) and `.debugOverlaySettingChanged` → presentation refresh.
- **DI gaps:** modes receive `SettingsProviding`, but `Logger`,
  `MauslosRuntimePresentation`, `VIMIndicatorWindow` and the app delegate read `UserSettings.shared` directly.
- **Settings UI facade:** `SettingsStore` (ADR 0012) mirrors values into `@Observable` properties for the Settings
  window and re-reads on `objectWillChange`. Fresh-install values live once in `UserSettings.Default`.
- `@AppStorage` outside SwiftUI views does not reliably publish changes; the target model (`@Observable` + typed
  persistence) is on the [roadmap](docs/roadmap.md#code-hygiene-and-swift-6) / [ADR 0007](docs/decisions/0007-settings-persistence.md).

## 10. Presentation

- **Hint/Action overlay:** `HintOverlay` keeps one `HintOverlayWindow` per display (`DisplayOverlayPool`), each with
  a layer-backed `HintOverlayDrawingView` that draws CoreText badges itself; no SwiftUI per hint
  ([hint-rendering.md](docs/architecture/hint-rendering.md), [ADR 0006](docs/decisions/0006-appkit-hint-overlay.md)). Windows are
  transparent, ignore mouse events, are reused across activations, and are ordered out on displays without targets.
- **Action palette:** a nonactivating `NSPanel` that becomes key but never main; a native `NSTextField` owns query
  editing (IME, dead keys, undo). The target app stays frontmost.
- **Grid:** SwiftUI Liquid Glass cells with per-column tints; layouts cached by exact screen size × columns × rows
  ([grid-layout-cache.md](docs/architecture/grid-layout-cache.md)).
- **FeedbackHUD:** non-focusable glass HUD for "no clickable elements" / scan failure, announced to VoiceOver.
- **Menu bar:** template SF Symbol per `MenuBarStatus` (active / paused / needs permission / failed), following
  `MauslosStatusModel` through observation. Clicking it opens a native `NSMenu` (`MenuBarMenuController`), so the
  system keeps an auto-hiding menu bar shown and the item highlighted. Commands are native items; SwiftUI draws only
  display rows (header, notes, key caps). Items are built on open, updated while open when the status changes, and
  released on close. [ADR 0013](docs/decisions/0013-menu-bar-native-menu.md).
- **Settings window** (`App/SettingsWindowManager.swift`, `UI/Settings/`): `NavigationSplitView` with task-based pages
  and search, one page built at a time, resizable, frame + last page restored. Views read `SettingsStore`
  (`@Observable` facade, write-through to `UserSettings`). Exists only while open.
- **Debug overlay** (`UI/Overlays/StatusOverlay.swift`): default off; shows mode and last actions when enabled.

## 11. VIM (experimental)

Default off (`VIMModeConfig.enabled = false`); a stored opt-in is preserved. When off, no VIM controller, observer,
timer or focus read exists. When on, VIM routes before modes: Insert passes keys, `⌥Esc` (configurable modifier)
enters Normal (blocked if focus is secure/unknown), `h j k l` move, Space-leader sequences enter modes.
`SecureFocusMonitor` keeps a lock-backed, fail-closed "is focus a secure field?" cache so the tap never does AX.
Known risk: some leader actions run through both the delegate and the returned effect (duplicate actions).
Policy and invariants: [docs/architecture/vim-mode.md](docs/architecture/vim-mode.md), [ADR 0005](docs/decisions/0005-vim-experimental-default-off.md).

## 12. Permissions and distribution

- **App Sandbox off** — cross-process AX fails with `AXErrorCannotComplete (-25211)` inside the sandbox
  ([ADR 0001](docs/decisions/0001-app-sandbox-off.md)).
- **Accessibility** is required for both the active event tap and AX. **Input Monitoring** is not preflighted; the
  setup guide mentions it only if tap creation fails twice despite trust.
- **Secure Input** (password fields, apps calling `EnableSecureEventInput`) stops keyboard events from reaching any
  tap. Mauslos cannot and must not bypass it.
- **Developer ID + notarization** (`scripts/release/sign-release.sh`): the designated requirement is bundle id + team,
  so the TCC grant survives updates ([ADR 0015](docs/decisions/0015-developer-id-notarization.md)). Local builds are ad
  hoc by default: a new TCC identity per rebuild.
- **App Translocation:** launching from a quarantined location runs a randomized copy; the setup guide detects
  `/AppTranslocation/` and asks the user to move the app.

## 13. Dependency injection and tests

Mode controllers and `EventTapManager` take protocols (`MouseControlling`, `SettingsProviding`,
`*ModeControlling`, `AccessibilityAccessing`, `WorkspaceApplicationProviding`, `DragEventPosting`,
`UserFeedbackPresenting`); production initializers default to the shared singletons. `MauslosRuntime` takes a
`makeInput` factory and a `RuntimePresenting`. Tests use fakes from `mauslosTests/TestSupport/MockDependencies.swift`
and AX fixtures; they never post global events or move the real cursor. Guide: [docs/engineering/testing.md](docs/engineering/testing.md).

## 14. Invariants checklist

Before merging a change that touches these areas, check:

- [ ] No AX call reachable from the tap callbacks, `handleEvent` or any MainActor path (all through
  `AccessibilityAccessing`).
- [ ] No live `AXUIElement`/`AXObserver`/`Unmanaged` outside `Accessibility/`; no new `@unchecked Sendable` around them.
- [ ] Effects re-validate the target (`TargetOperationRequest`) and use the returned frame.
- [ ] Scan commits go through `LatestScanCoordinator` (or the Action/preparation equivalents with generation guards).
- [ ] Drag events only via `InteractionSession`; new terminal paths call `cleanup`.
- [ ] New tasks/timers/observers are cancelled in `quiesce` and joined in `drain`.
- [ ] The tap callbacks never wait for main and never read `UserSettings`; new routing state lives in `InputRouter`,
  new settings it needs in `RoutingSnapshot`; main-initiated mode changes run inside `withModeTransaction`; mouse
  events stay in the listen-only tap.
- [ ] Every consumed key-down goes through `consumedKeyDowns`, so its key-up/auto-repeat never leaks to apps.
- [ ] Activation changes keep entry rule and in-layer rule separate (`allowsEntry`/`allowsStaying`) and tap
  detection timer-free.
- [ ] Coordinates converted explicitly; no `NSScreen.main` as "current display".
- [ ] Logs contain counts/durations only.
- [ ] VIM-off state stays resource-free.

## 15. Project layout

Folders follow the layers in §2: system seams at the bottom, features on top, UI at the edge.
`mauslosTests/` mirrors the same tree.

```text
mauslos/
├── App/            entry point, AppDelegate, runtime state machine, permission flow, login item, settings window
├── Input/          tap thread: event taps, pure InputRouter, routing core + effect queue, activation model
├── Engine/         EventTapManager (+ extensions): main side of input — effects, mode glue, motion, drag, displays
├── Pointer/        synthesized mouse output: clicks, moves, scroll, drag session, motion model, frame clock
├── Geometry/       GlobalPoint/AppKitPoint types, DisplayGeometry (the only converter), live screen snapshot
├── Keyboard/       layouts, key labels, key-map editing, binding advice
├── Accessibility/  scanner actor + extensions, transport, observer, request/snapshot values, coordinators
├── Features/
│   ├── Hint/       controller, idle preparation, AppKit/CoreText overlay, matcher
│   ├── Grid/       geometry-only controller, native overlay, intent strip, click echo, layout cache
│   ├── Action/     palette controller, nonactivating panel, off-main search  (contract: docs/architecture/action-mode.md)
│   ├── Scroll/     scroll-area selection, validation, highlight
│   ├── Drag/       pick-source/pick-target gesture player, drag feedback
│   └── VIM/        experimental state machine, secure-focus monitor, indicator  (default off)
├── Settings/       UserSettings + versioned migration
├── UI/             Settings window, MenuBar, Onboarding (setup guide), Keys (recorders), Overlays (HUD, debug)
├── Support/        Logger, DI protocols
└── Resources/      Info.plist, Assets.xcassets (placeholder icon, docs/architecture/app-icon.md), Localizable.xcstrings (en + de)
mauslosTests/     same tree + Performance/ (opt-in audits) + TestSupport/ (fakes, AX fixtures)
bin/                gate, tool installer, doc-ref checker, Xcode selection, xcresult summary
scripts/release/    packaging, signing + notarization, release notes, appcast, Homebrew cask + tap
tools/              ax-dumper.swift (dump the focused app's AX tree), versions.env (pinned gate tools)
landing/            product website (Astro, own toolchain)
```
