# Mouseless — Apple Staff Engineering Review

> **Historical (reviewed `cfce5680`, 2026-07-11).** File names such as `ConcurrentAccessibilityScanner`, `HintCacheManager`, `UIChangeWatcher` no longer exist. Current truth: [ARCHITECTURE.md](../../ARCHITECTURE.md), [known-issues.md](../engineering/known-issues.md); current assessment: [2026-10-31 senior review](2026-10-31-senior-apple-review.html).

> `read_when`: planning release readiness, changing event routing, AX scanning, drag behavior, overlays, settings,
> CI, privacy, or open-source governance.
>
> Review date: 2026-07-11 · Revision: `cfce5680` (`qtsmlpnp`) · Working copy initially clean

## Executive verdict

Mouseless has a promising native foundation: AppKit at system seams, SwiftUI for presentation, bounded AX scans,
multi-display geometry helpers, structured logging, protocol injection, and a clean lint/format baseline. It is not yet
release-ready at Apple-native or Mitchell Hashimoto/Ghostty quality. The main risks are behavioral correctness, latency
inside the global input path, false-green CI, weak lifecycle ownership, and accessibility semantics.

**Ship recommendation: NO-GO for public 1.0.** Fix P0 findings, make CI genuinely blocking, establish measured performance
budgets, and complete one permission-to-first-success usability pass before inviting general users.

| Area | Current | Release bar | Verdict |
|---|---:|---:|---|
| Input correctness | 4/10 | 9/10 | Drag and leader-action defects |
| Performance architecture | 5/10 | 9/10 | AX work effectively MainActor-isolated; event-tap IPC |
| Native UI/UX | 6/10 | 9/10 | Good primitives; nonsemantic custom interactions and incomplete onboarding |
| Accessibility | 5/10 | 9/10 | Labels in settings; overlays ignore key system accommodations |
| Test confidence | 3/10 | 9/10 | 11.71% app coverage; central paths untested |
| CI/release discipline | 3/10 | 9/10 | Failures explicitly allowed; contributor build signing issue |
| Open-source readiness | 2/10 | 9/10 | License and governance/security docs absent |

## Review basis

- Read architecture, permissions, optimization, scanning, multi-monitor, VIM, scroll, and release documentation.
- Inspected all production/test file inventory and the event, AX, overlay, settings, packaging, and CI paths in depth.
- Reviewed the existing settings screenshot and launched an unsigned local debug build. Screen capture was unavailable to
  the review process, so visual judgments beyond the checked-in screenshot are source-based and need a manual design QA pass.
- Compared product principles with Mitchell Hashimoto's public Ghostty posture: optimize measured real-world workloads and
  deliver genuinely platform-native behavior, not merely native rendering. Sources:
  [Ghostty performance discussion](https://github.com/ghostty-org/ghostty/discussions/4837),
  [Ghostty platform-native goals](https://mitchellh.com/writing/ghostty-is-coming), and
  [AppKit/SwiftUI trade-offs](https://mitchellh.com/writing/ghostty-devlog-002).
- Compared UI findings with Apple's current
  [Settings guidance](https://developer.apple.com/design/human-interface-guidelines/settings),
  [Search Field guidance](https://developer.apple.com/design/human-interface-guidelines/search-fields),
  [SwiftUI accessibility fundamentals](https://developer.apple.com/documentation/swiftui/accessibility-fundamentals),
  [Reduce Motion](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducemotion), and
  [Differentiate Without Color](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilitydifferentiatewithoutcolor).

### Verification snapshot

| Check | Result |
|---|---|
| `jj status` before review | Clean |
| `swiftlint lint --strict` | Pass, 0 violations |
| `swiftformat . --lint` | Pass, 0 files need formatting |
| Documented `xcodebuild build ...` | **Fail**: hardcoded Team ID requires unavailable Mac Development certificate |
| Unsigned build with `CODE_SIGNING_ALLOWED=NO` | Pass |
| Unsigned tests with `CODE_SIGNING_ALLOWED=NO` | Pass |
| Product code coverage from `.xcresult` | **11.71%** (`1621/13846` regions) |
| Swift language mode from compiler invocation | **Swift 5**, not Swift 6 |

## P0 — release blockers

### P0.1 Drag mode toggles twice and can leave macOS stuck dragging

> **Implemented:** JJ change `lopskqvz` (`fix: centralize drag interaction lifecycle`) replaces distributed toggles with
> one idempotent `InteractionSession`, recording-poster regressions, and lifecycle cleanup coverage. Manual macOS drag,
> sleep, and TCC-revoke QA remains part of release verification. This breadcrumb closes P0.1 only; other review findings
> remain unchanged.

**Evidence**

- `Core/EventTapManager+Modes.swift:12-17` and `:42-47` toggle drag before activating Hint/Grid Mode.
- `HintMode/HintModeDelegate.swift:126-132` and `GridMode/GridModeController.swift:55-59` then notify that drag started.
- `Core/EventTapManager+Delegates.swift:41-58` and `:133-150` toggle again on start and again on completion/cancel.

**Failure sequence**

1. Entry posts mouse-down.
2. Start delegate immediately posts mouse-up.
3. Completion posts mouse-down instead of mouse-up.
4. The OS can remain in a drag state after Mouseless exits the mode.

**Root cause**: `toggleDrag` is a shallow, stateful interface with distributed lifecycle ownership.

**Required change**

- Replace `toggleDrag` with idempotent `beginDrag(at:modifiers:)`, `updateDrag(to:)`, and `endDrag(at:modifiers:)`.
- Make one interaction-session module the sole owner of drag state.
- On app disable, event-tap failure, permission revoke, sleep, termination, and unexpected mode cancellation: always call
  `endDrag` if a drag session exists.

**Acceptance tests**

- Hint/Grid `enter → complete`: exactly `down, dragged*, up`.
- Hint/Grid `enter → escape`: exactly `down, up`.
- Disable/revoke/terminate while dragging: final event is `up`.
- Repeated begin/end calls are harmless.

### P0.2 The “concurrent” AX scanner is effectively MainActor-isolated

**Evidence**

- `mouseless.xcodeproj/project.pbxproj:378` and `:410` set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
- `HintMode/ConcurrentAccessibilityScanner.swift:13` has no explicit non-main isolation.
- `ConcurrentAccessibilityScanner+Tree.swift:104-157` performs synchronous recursive AX IPC.
- The compiler invocation contains `-default-isolation=MainActor -swift-version 5`.

`Task.detached` and task groups do not solve this: calls to the implicitly MainActor-isolated scanner hop back to the main
actor. Per-window tasks therefore serialize synchronous cross-process work on the actor also responsible for UI and the event
tap run loop.

**Required change**

Deepen an `AccessibilityScanner` module:

```swift
struct ScanRequest: Sendable {
    let pid: pid_t
    let desktop: DesktopSnapshot
    let configuration: HintScanConfiguration
    let deadline: ContinuousClock.Instant
}

struct ScanSnapshot: Sendable {
    let pid: pid_t
    let generation: UInt64
    let targets: [TargetSnapshot] // values only; no AXUIElement
    let metrics: ScanMetrics
}

protocol AccessibilityScanning: Sendable {
    func scan(_ request: ScanRequest) async throws -> ScanSnapshot
}
```

- Execute all AX calls on a dedicated serial executor/queue. More concurrent callers do not make target-app main-thread AX
  replies faster.
- Pass a captured PID and immutable configuration in; never ask `frontmostApplication` midway.
- Return value snapshots only. Resolve a live AX element immediately before activation.
- Support cancellation/deadline and generation checks.
- Add `OSSignposter` intervals for total scan, nodes, IPC calls, first result, and post-processing.

### P0.3 Synchronous AX IPC runs inside the global event-tap callback

**Evidence**

- `Core/EventTapManager+Routing.swift:62-79` checks secure-field focus while routing each VIM key event.
- `VIM/VIMModeController.swift:113-125` synchronously queries focused element and role in another process.

A slow or hung target app can block the CGEvent tap, trigger `.tapDisabledByTimeout`, add typing latency, and lose input.
Re-enabling the tap after timeout (`EventTapManager+Routing.swift:41-49`) treats the symptom.

**Required change**

- Event-tap callback budget: pure snapshot read + deterministic state transition only; no AX, AppKit window creation,
  settings persistence, clipboard access, logging string construction, or arbitrary callbacks.
- Maintain secure-focus state asynchronously through `AXObserver` focus notifications. Fail safe into Insert mode when state
  is unavailable or stale.
- Return a small `RoutingEffect` value and enqueue effects outside the callback.
- Instrument callback duration and count timeout disables.

**Provisional budget**: p99 callback under 1 ms; no cross-process IPC. Validate on Intel and Apple Silicon under Xcode,
Electron, and an intentionally unresponsive test target.

### P0.4 CI is intentionally false-green

**Evidence**

- SwiftLint uses `continue-on-error: true`: `.github/workflows/ci.yml:23-36`.
- SwiftFormat records failure then continues: `:50-60`.
- Tests use `continue-on-error: true`: `:141-151`.
- Build report tests `$?` in a later step after successful `echo`, so its status message is not the build result: `:112-121`.

This contradicts the documented gate order and permits broken code on `master`.

**Required change**

- One required quality workflow, ordered lint → format → build → test; every failure exits nonzero.
- Keep report generation under `if: always()`, but never suppress the original failure.
- Make the required workflow a branch protection check.
- Pin action/tool versions; cache tools where appropriate.
- Add a Release configuration build and Swift 6 concurrency check.
- Make test artifacts optional only when no result exists; do not use report steps as status sources.

### P0.5 VIM leader actions can execute twice

**Evidence**

- `VIM/VIMModeController.swift:345-382` calls `delegate?.vimModeDidRequestAction(action)` and returns `.action(action)` for
  click/scroll/drag actions.
- `Core/EventTapManager+Delegates.swift:179-181` executes the delegate request.
- `Core/EventTapManager+Routing.swift:112-114` executes the returned `.action` again.

A leader-mapped click can become a double click; a double click can become two double clicks; drag toggle can revert itself.
This can cause destructive or surprising actions.

**Required change**

- One state-machine output, one effect. Remove action side effects from `VIMModeController`; it should only return a value.
- Apply the same rule to movement/state notifications: observable state publication may be separate, but user actions must have
  exactly one owner.
- Regression-test every `VIMAction` from direct mapping and leader sequence with exact effect count.

## P1 — high-priority findings

### P1.1 Visible rows disappear after scrolling

`ConcurrentAccessibilityScanner+Tree.swift:249-263` scans only the first 50 `AXChildren`. In large lists, visible rows may
have later child indices, so all 50 scanned children can be offscreen while the desired visible rows are skipped.

**Fix**: request and prioritize `AXVisibleChildren`; otherwise page/bisect based on frames or use an app-specific adapter.
Never use prefix truncation as the visibility policy.

### P1.2 Frameless AX containers prune valid descendants

`ConcurrentAccessibilityScanner+Tree.swift:127-156` requires every node to have a frame intersecting the viewport before
recursing. AX roots and structural groups can omit geometry while their children are valid.

**Fix**: separate traversal eligibility from candidate eligibility. Hidden/ignored roles can prune; missing candidate geometry
must not automatically prune descendants. Propagate the previous clip when a container has no usable frame.

### P1.3 Action Mode scan can resurrect UI after cancellation

`ActionModeController.swift:76-103` creates an unowned Task. `deactivate()` at `:106-128` does not cancel it. Completion has no
`isActive`, activation generation, or PID check and can refill state and create a Hint overlay after Escape or app switch.

**Fix**: store/cancel `scanTask`; capture `(pid, generation)`; check both plus `isActive` before every state commit. Apply the
same pattern to all mode activation tasks.

### P1.4 Cache results can be stamped with the wrong app

`HintCacheManager.triggerBackgroundScan()` captures a bundle ID, but the scanner independently reads the current frontmost app.
If focus changes during an ongoing scan, `isScanning` rejects the new request and the old result can be committed under stale
identity. The next valid scan may never run.

**Fix**: request by PID, generation-stamp results, coalesce into “latest request wins,” and automatically launch a pending scan
after the current one finishes/cancels.

### P1.5 “Lightweight” cache retains live AX references and does not refresh

- `HintCacheManager.swift:93-100` stores both full `[HintableElement]` and value `[CachedHintEntry]`.
- Full entries retain `AXElementRef`; value entries and `resolveElement` have no production callers.
- `HintModeDelegate.swift:134-140` says it triggers a background refresh, but only invalidates.

**Fix**: choose one coherent cache. Recommended: value-only `ScanSnapshot`, keyed by PID + window generation + display
configuration. Resolve target at activation. A cache hit should schedule a real refresh only when stale-while-revalidate policy
says so.

### P1.6 Disabling Mouseless does not stop AX observers/scans

`AppDelegate.startEventTap()` starts `HintCacheManager` before event-tap success (`AppDelegate.swift:121-125`). Toggle-off and
permission revocation stop only the tap and overlays (`:95-103`, `:178-196`). Mouseless can remain disabled while watching and
scanning other apps.

**Fix**: one runtime-lifecycle module owns tap, cache, observers, timers, indicators, and drag cleanup. `start()` is transactional;
`stop(reason:)` is complete and idempotent.

### P1.7 Swift 6 claim is false; unchecked sendability masks design debt

Both app configurations set `SWIFT_VERSION = 5.0` (`project.pbxproj:381`, `:413`). README and architecture claim Swift 6.
`HintableElement` and `AXElementRef` use `@unchecked Sendable` to pass live AX objects across tasks.

**Fix**: migrate to Swift 6 language mode with complete strict concurrency. Replace cross-task AX references with Sendable value
snapshots and a confined executor. Do not silence diagnostics globally.

### P1.8 Tests pass without protecting central behavior

- `EventTapManagerTests.swift:31-51`: `XCTAssertTrue(true)` placeholders.
- `AccessibilityScannerTests.swift:116-148`: tests reimplement algorithms instead of invoking production.
- Production hint generation already differs from the mirrored two-character expectation.
- `ClickIntegrationTests.swift:22-68`: calls mocks and asserts mocks recorded their own calls.
- `MouseControllerTests.swift:20-51`: moves the real cursor.
- Measured production coverage: 11.71%.

**Fix**: introduce internal adapters for event tap, AX transport, CGEvent posting, clock, workspace focus, and display snapshot.
Test production interfaces and state transitions. Keep a small opt-in system suite for real permissions/events. Add regression
tests for every P0/P1 defect before implementation.

### P1.9 Cursor state creates edge overshoot and stale clicks

- `MouseController.moveTo` stores the requested point as `intendedPosition` before clamping (`MouseController.swift:54-60`).
  Holding against an edge accumulates invisible overshoot; reversing appears stuck until it unwinds.
- The position cache survives for two seconds (`:74-80`) without observing physical mouse movement. A discrete click can target
  the previous Mouseless position after the user moved the mouse.
- Diagonal vectors are explicitly not normalized (`:44-50`) and therefore move about √2 faster.

**Fix**: clamp before storing intended position; scope cache to an active movement session; query actual position for discrete
actions; normalize combined vectors; integrate movement by elapsed time or display cadence, not fixed displacement per 16 ms tick.

### P1.10 Hint activation discards semantic AX actions

Hint Mode reduces a scanned element to a point (`HintModeDelegate.swift:84-103`), then EventTapManager warps, waits a magic 50 ms,
and synthesizes a click (`EventTapManager+Delegates.swift:12-32`). Action Mode already uses semantic `AXPress`.

Deepen a `TargetActivation` module:

```swift
enum ActivationPreference: Sendable {
    case semanticFirst(moveCursor: Bool)
    case physicalClick
}

enum ActivationResult: Sendable {
    case performedSemanticAction
    case performedPhysicalFallback
    case staleTarget
    case unsupported
}

protocol TargetActivating: Sendable {
    func activate(_ target: TargetSnapshot, preference: ActivationPreference) async -> ActivationResult
}
```

Attempt `AXPress`/supported semantic action first; optionally move the cursor; resolve and use CGEvent only as explicit fallback.
This removes the delay, works better under occlusion, and keeps a physical-click compatibility option.

### P1.11 Action overlay is visually custom but semantically shallow

`ActionOverlayView.swift:58-95` paints text and a cursor instead of using `TextField`/`NSSearchField`; result rows use
`.onTapGesture` rather than Buttons (`:115-141`). VoiceOver, Voice Control, text services, selection, and standard search
semantics are therefore weak or absent.

**Fix**: use a real search field or provide complete search-field AX role/value/actions; use Button rows with explicit labels,
values, hints, and selected state. Preserve keyboard-first routing without removing semantic controls.

### P1.12 Privacy-sensitive logs are public

`Logger.swift:68-88` formats every message with `%{public}@`. Hint Mode logs typed characters and screen coordinates
(`HintModeDelegate.swift:63-97`); other modes log positions and key codes.

**Fix**: adopt modern `os.Logger` privacy interpolation, default dynamic values to private, remove raw typed characters and
coordinates, and gate temporary diagnostics behind separate consent. Document data retention and provide a redacted diagnostics
export.

### P1.13 Contributor build and open-source governance are incomplete

- Documented build fails without the maintainer's hardcoded development team/certificate.
- Missing: `LICENSE`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, issue/PR templates.
- No threat model or privacy document for a global keyboard/AX tool.

**Fix**: make Debug/contributor signing automatic or disabled without a team; select and add an SPDX license before publishing;
add contribution, security, privacy/threat-model, architecture, support, and responsible-disclosure policies.

## P2 — quality and polish

### P2.1 Permission onboarding is incomplete and unnecessarily restarts

The first-run UI centers Accessibility only. Input Monitoring appears later only after event-tap failure. After Accessibility is
granted, onboarding launches `/bin/sh` with `sleep 0.5; open` (`OnboardingWindow.swift:182-193`) and forces a restart.

Design a single native permission journey:

1. Explain why each permission is needed, before prompting.
2. Show separate live states for Accessibility and Input Monitoring.
3. Detect install/translocation and offer a standard move-to-Applications path.
4. Retry startup in-process when trust changes; restart only when macOS actually requires it.
5. End with an interactive first-success exercise: move, click, Escape, recover.

### P2.2 Settings window misses several macOS conventions

- Manual `NSWindow` includes `.miniaturizable`; Apple recommends dimming minimize/maximize for settings.
- Window title remains “Mouseless Settings” instead of reflecting the current pane.
- Most recently selected pane is not restored.
- Six panes and dense expert controls at fixed 600×550 lack settings search.
- Developer/experimental options share the main General pane.

Keep the native pane toolbar, but use a real Settings scene/window command where possible, wire Command–Comma, restore selection,
update titles, and consider searchable sidebar navigation if the surface keeps growing. Move diagnostics/experimental scan controls
behind an Advanced pane.

### P2.3 System accessibility accommodations are ignored

Action, Hint, VIM, and Grid overlays animate regardless of macOS Reduce Motion in several paths. Status uses red/green color alone;
hint/drag state also relies heavily on color. No code reads Reduce Motion, Differentiate Without Color, or Increased Contrast.

**Fix**: centralize `AccessibilityPresentationPolicy`; system settings always win over app animation preference. Add glyph/shape/text
state, high-contrast strokes, robust label contrast on arbitrary content, and VoiceOver descriptions for transient mode state.

### P2.4 Visual defaults and copy contradict the product

- Debug overlay defaults on (`UserSettings.swift:54`) although logging is opt-in and the control lives under Developer.
- General Settings says scan-depth default is 15 (`GeneralSettingsView.swift:70-74`); runtime default is 30
  (`UserSettings.swift:45-46`).
- All user-facing strings are English-only; no localization catalog exists.
- Menu-bar status uses red/green alone and offers no direct permission health state.

Ship debug UI off, derive copy from shared defaults, add a string catalog, and show actionable status such as Active, Paused,
Permission Needed, or Secure Input instead of a colored dot alone.

### P2.5 One union-sized overlay is fragile on complex displays

Hint Overlay creates one borderless window spanning the union of all displays (`HintOverlayWindow.swift:55-60`, `:95-121`).
Far-apart/mixed-scale displays enlarge the compositing surface and complicate scale, Spaces, and display reconfiguration.

Prefer an overlay coordinator with one window per `NSScreen`, value-state partitioned per screen, and display-change handling.
Profile before/after WindowServer cost; do not change solely on intuition.

### P2.6 Action overlay crashes when no screen is available

`ActionOverlayWindow.swift:15-17` calls `fatalError`. Display reconfiguration and headless tests can hit this.

Use a failable creation path and cancel Action Mode with a logged, user-visible recoverable state.

### P2.7 Performance claims are not observable

Docs state concrete latency figures, but production contains no signposts, counters, performance tests, or baselines. Add a compact
performance harness and exportable signposts before further optimization.

## Architecture deepening opportunities

### 1. Accessibility scan module — Strong

**Files**: `HintMode/ConcurrentAccessibilityScanner*`, `ScrollMode/ScrollAreaScanner.swift`, `ActionMode/ActionScanner.swift`,
`HintCacheManager.swift`, `UIChangeWatcher.swift`.

**Problem**: scanning policy, frontmost-app discovery, AX transport, cache identity, concurrency, and live references leak across
seams. Hint and Scroll duplicate WebArea discovery and browser enabling.

**Deepen**: one PID-bound async interface; internal adapters for AX transport and scan profiles; value snapshots out; cache and
metrics inside. This creates locality for correctness/performance and leverage across Hint, Action, and Scroll.

### 2. Input runtime + interaction session — Strong

**Files**: `EventTapManager*`, `MouseController.swift`, mode delegates/controllers, `AppDelegate.swift`.

**Problem**: EventTapManager mixes callback routing, runtime lifecycle, effect execution, drag ownership, timers, and UI callbacks.
The interface is spread over delegates and mutable controller state.

**Deepen**: a pure `InputRouter` state machine returns effects; a runtime module owns tap + effect queue; an interaction-session
module owns movement/scroll/drag invariants. The deletion test succeeds: removing it would redistribute safety rules across every
mode, so the module earns its seam.

### 3. Target activation module — Strong

**Files**: Hint/Action/Scroll target models, `ActionItem.swift`, `EventTapManager+Delegates.swift`, `MouseController.swift`.

**Problem**: semantic AX actions and physical CGEvent clicks are separate products with inconsistent behavior and arbitrary delays.

**Deepen**: one target interface hides resolution, semantic action choice, cursor policy, fallback, stale-target detection, and
typed results. Tests exercise the same interface callers use.

### 4. Configuration snapshots — Worth exploring

**Files**: `SettingsProviding.swift`, `UserSettings.swift`, all mode initializers, `MockDependencies.swift`.

**Problem**: `SettingsProviding` is a shallow 25+ property interface. Every module learns global mutable configuration; mocks grow
with unrelated properties.

**Deepen**: persistence maps UserDefaults to versioned domain configuration. Each module receives a focused immutable snapshot
(`MovementConfiguration`, `HintScanConfiguration`, `ActionModeConfiguration`). Add a settings-change stream only where live updates
are required.

## Performance and quality budgets

Treat these as initial engineering budgets to validate, not marketing claims.

| Metric | Budget | Measurement |
|---|---:|---|
| Event-tap callback | p99 <1 ms; 0 AX calls | signpost around callback |
| Tap timeout disables | 0 in 30-minute stress run | counter |
| Cached Hint first frame | <16 ms | activation → window presented |
| Uncached first useful hints | <100 ms perceived | progressive first batch |
| Native simple full scan | p95 <200 ms | Finder/Settings corpus |
| Electron full scan | p95 <400 ms | VS Code/Obsidian corpus |
| Xcode full scan | p95 <800 ms | stable workspace fixture |
| Overlay render | p95 <8.3 ms on 120 Hz | Instruments SwiftUI/WindowServer |
| Idle CPU | establish baseline; no periodic scanning when disabled | Energy Log + signposts |
| Cache identity defects | 0 under rapid app switching | deterministic stress test |

Test real-world workloads first, matching Ghostty's public performance philosophy. Keep adversarial fixtures for timeouts, stale AX
objects, huge lists, mixed-scale displays, and cancellation; do not optimize synthetic throughput at the expense of common flows.

## Recommended implementation sequence

Use small JJ changes, one invariant per change. Do not combine architecture work with visual redesign.

1. **Safety regressions**: add failing drag and VIM single-effect tests.
2. **Drag correctness**: introduce idempotent drag interface; one lifecycle owner.
3. **Pure routing**: make VIM and classic routing side-effect-free; exact effect tests.
4. **Real CI gate**: remove failure suppression; fix contributor signing; protect master.
5. **Action cancellation**: task ownership, generation/PID validation across all modes.
6. **Scanner confinement**: value snapshots, explicit executor, PID requests, cancellation, signposts.
7. **Traversal correctness**: `AXVisibleChildren`, frameless containers, app-switch stress corpus.
8. **Runtime lifecycle**: transactional start/stop; cache/observer/timer/drag cleanup.
9. **Target activation**: semantic-first behavior with explicit physical fallback.
10. **Swift 6 migration**: complete strict concurrency; remove unchecked live AX transport.
11. **Native UX/accessibility**: real search semantics, permission journey, system accommodations, settings conventions.
12. **Open-source/release hardening**: license, security/privacy/governance, notarized distribution, Homebrew Cask.

Each change should include:

- failing regression or measurable baseline first;
- behavior/API documentation update in the same change;
- `swiftlint`, `swiftformat`, unsigned build, tests;
- performance comparison when touching event/AX/render hot paths;
- `jj describe` using Conventional Commit wording.

## Release exit criteria

- [ ] All P0 findings fixed and regression-tested.
- [ ] No P1 correctness/lifecycle finding left open without an explicit release-blocking decision record.
- [ ] CI cannot be green after lint, format, build, or test failure.
- [ ] Swift 6 complete strict concurrency passes without broad unchecked escape hatches.
- [ ] Event-tap stress test shows zero timeout disables.
- [ ] Performance budgets measured on at least one Intel and two Apple Silicon classes, including 120 Hz and multi-monitor.
- [ ] VoiceOver, Voice Control, Full Keyboard Access, Reduce Motion, Differentiate Without Color, Increased Contrast verified.
- [ ] Permission journey tested from a clean TCC state and from Downloads/App Translocation.
- [ ] Disable/revoke/quit/sleep always releases drag and stops scanning/observers/timers.
- [ ] Debug logging/overlay off by default; privacy behavior documented.
- [ ] License, contribution, security, code-of-conduct, privacy/threat-model documents present.
- [ ] Signed, hardened, notarized artifact verified on a clean Mac; Homebrew install/uninstall/upgrade tested.

## Handoff notes for the next AI agent

Start with P0.1 and P0.5 together only at the design level; implement as separate JJ changes. The current tests do not exercise
`EventTapManager` routing despite DI already existing. First expose a production test seam for `RoutingEffect` and event posting.
Avoid adding more broad protocols: deepen the input module and keep CGEvent/AX adapters internal. Before moving scanner code off
MainActor, introduce value-only scan results; otherwise Swift 6 migration will merely move `@unchecked Sendable` debt around.

Do not trust existing performance numbers until signposts are in place. Do not delete app-specific AX heuristics without corpus
evidence. Do not publish the repository until a license is selected.
