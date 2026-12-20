# Accessibility scanning

> read_when: changing AX traversal, target resolution, scan cancellation, performance metrics, or
> Hint/Action/Scroll scan behavior

Attribute selection and the per-operation matrix are specified in
[Accessibility attribute profiles](accessibility-attribute-profiles.md).

This document is the contract for Mauslos's Accessibility subsystem. The implementation favors explicit ownership
and real-workload observability over speculative parallelism.

## Decision record: interface designed twice

Three viable interfaces were evaluated before implementation.

| Variant | Depth | Locality | Leverage | Cancellation | Testability |
|---------|-------|----------|----------|--------------|-------------|
| Per-mode services: `HintScanning`, `ActionScanning`, `ScrollScanning` | Medium; each can be optimized alone | Good within a mode, poor across AX concerns | Low; transports and traversal drift | Each caller invents lifecycle rules | Good locally, weak cross-mode invariants |
| Streaming `AsyncThrowingStream<TargetSnapshot>` | Deep producer; supports progressive display | Cancellation and partial state spread into every UI | Medium; one stream, many policies | Strong producer cancellation, complicated stale partial commits | Harder deterministic ordering and snapshot assertions |
| Unified scoped request/complete snapshot plus latest-wins coordinator | Deep AX module, shallow callers | AX ownership, traversal, and metrics colocated | High across Hint, Action, Scroll, focus, and actions | Explicit checkpoints plus commit guard | Pure transport/clock fixtures; deterministic lifecycle tests |

The third variant was selected. Streaming could improve time-to-first-frame later, but it would make partial-result
ownership and app-switch invalidation part of every mode. The current design records first-useful-result latency
without exposing partial state.

## Public shape

The internal module exposes one small async capability:

```swift
protocol AccessibilityScanning: Sendable {
    func scan(_ request: ScanRequest) async throws -> ScanSnapshot
}
```

`AccessibilityAccessing` adds two related operations through the same confinement boundary:

- `focusedRole(for:)` for an explicitly PID-bound VIM secure-focus refresh;
- `perform(_:)` for just-in-time target validation and action.

There is no mode-specific transport API. Scope belongs to immutable configuration:

- `.hints`;
- `.actions(includeMenuBar:includeSystemMenu:)`;
- `.scrollAreas`.

## Request contract

`ScanRequest` is constructed synchronously on the MainActor after reading the frontmost application exactly once.
It contains:

- explicit PID and optional bundle identifier;
- `DesktopSnapshot` with immutable Accessibility-coordinate display frames;
- immutable scan configuration and scope;
- generation owned by `LatestScanCoordinator`;
- optional `ContinuousClock.Instant` deadline.

The scanner never resolves “current app” itself. A frontmost-app change therefore cannot restamp work already in
flight.

## Executor and ownership

```text
MainActor request factory
  |
  v
LatestScanCoordinator (PID + generation)
  |
  v
AccessibilityScanner actor
  |
  +-- custom DispatchSerialQueue: com.smponi.mauslos.accessibility
      +-- synchronous batch attributes
      +-- actions and parent/hit-test queries
      +-- AXObserver setup/teardown
      +-- focused-element reads
  |
  v
ScanSnapshot (Sendable values)
```

Production creates one serial queue and injects it into both `AccessibilityScanner` and
`SystemAccessibilityObserver`. This avoids:

- MainActor execution caused by the project's default actor isolation;
- blocking Swift's cooperative global executor with synchronous IPC;
- concurrent use or transfer of live AX/CF handles;
- three independent queues racing the same target process.

`SystemAXNode` is a retained, deliberately non-Sendable handle. It exists only inside the scanner actor.
`SystemAccessibilityTransport` holds no scan state. No `AXUIElement`, `AXElementRef`, `Unmanaged`, observer, or
run-loop source appears in a request, result, or mode.

**Own process.** A hint, Action or Scroll scan over Mauslos's own windows (setup guide practice step, Settings) targets
its own PID. That request is not IPC: HIServices hands it straight to AppKit, which runs its accessibility code
(`NSView` frames, `NSImageView` images, `AXPress` actions) on the calling thread. On the scanner executor that tripped
AppKit's main-thread assertion (`_NSAsynchronousPreparation`, SIGABRT; v1.0.0-rc.1, tapping right ⌥ in the setup
guide). `SystemAXNode` records its PID (`AXUIElementGetPid`, local), and every element call of
`SystemAccessibilityTransport` goes through `OwnProcessAXRouting`: own PID off main → `DispatchQueue.main.sync`,
everything else stays on the executor. Deadlock-free because main never waits synchronously for the AX executor.
Idle hint preparation skips the own process anyway.

Serial execution is a correctness decision and the initial performance policy. Accessibility requests are
synchronous cross-process calls, and target applications commonly serialize relevant UI work. More local workers
can add contention without increasing target-side capacity. Reconsider bounded parallelism only with traces from
native, Electron, and Xcode workloads that show independent service capacity.

## Traversal and batching

One batch attribute request per visited node gathers only the fields required by that operation. `AXAttributePlan`
composes a shared traversal base with Hint, Action, optional experimental, or Scroll semantics; Menu, Focus, and
target-resolution operations use dedicated plans. Batches contain 1–14 attributes instead of the former fixed 19.
Missing fields receive safe defaults in an internal node snapshot, and the snapshot cache is keyed by node plus plan.
See [Accessibility attribute profiles](accessibility-attribute-profiles.md) for the exact matrix and reductions.

Traversal rules:

1. checkpoint cancellation and deadline before every node/menu boundary;
2. enforce existing screen depth, result, and cycle bounds (menu bounds and web-wrapper depth remain audit debt);
3. ignore hidden and explicitly excluded roles;
4. add a value target if the node matches the scope;
5. use `AXVisibleChildren` when available, including an empty array; fall back to `AXChildren` only if unavailable;
6. traverse frameless containers so positioned descendants remain discoverable;
7. stop below leaf controls; web wrappers currently preserve/reset effective depth, not absolute nesting;
8. in Chromium web content, skip action lookups that cannot match and clipped-away subtrees
   ([Chromium fast paths](electron-accessibility.md#chromium-fast-paths));
9. deduplicate and assign hints after traversal.

The former arbitrary first-50 child prefix is gone. Screen result caps remain: 300 targets for Hint/Action and 50 for
Scroll. Menu discovery currently bypasses those caps and its own cycle/depth limits; see the
performance audit (2026-09).

The transport creates retained child handles only for the selected list. `totalChildCount` preserves the full
`AXChildren` count for Scroll heuristics. Menus continue to use all children, including closed commands.
[Visible traversal implementation, regression coverage and measurements](ax-visible-traversal.md).

## Latest request wins

`LatestScanCoordinator` is the MainActor lifecycle owner:

1. increment generation;
2. cancel the previous task;
3. build a request using that exact generation;
4. reject a mismatched request immediately;
5. await the scanner;
6. commit only if task, PID, request generation, result generation, and coordinator state still match.

`cancel()` increments generation, clears PID, cancels the task, and removes its commit capability.

AX APIs cannot cancel a synchronous IPC call already executing. Cancellation is therefore cooperative at the next
scan boundary. The stronger guarantee is at the state seam: a cancelled or stale task cannot update UI state,
even if the system call later returns.

## Target actions

Snapshots are observations, not capabilities. Immediately before use:

- create a fresh application element for the snapshot PID;
- for screen targets, require the exact registered snapshot and retained AX node, reread its current attributes,
  then hit-test the current center and require that same node in a bounded parent chain;
- match role/subrole and the optional identifier/label values on that exact registered node; icon-only targets may
  have neither identifier nor label because the fresh hit-test supplies object identity;
- require the freshly read frame to remain within the expected frame tolerance;
- for menu targets, traverse the recorded menu breadcrumb;
- validate or perform the requested action on the confined executor.

A mismatch returns `.staleTarget`. Click and drag use the newly validated frame, not a cached coordinate. Scroll
selection similarly validates before committing its target point.

## Hint freshness

Hint Mode may prepare candidates while idle, then freshly validate each retained node before displaying hints.
Invalid preparation falls back to discovery. Action Mode discovers on every activation and streams cumulative values
into search. See [Hint preparation and Action streaming](hint-preparation-and-action-streaming.md) for invalidation,
retention bounds, exact-node action checks, measurements and the limitation of unreported newly added elements.

## Event-tap protection

`VIMModeController.checkSecureFieldFocus()` only reads lock-backed value state. `SecureFocusMonitor` registers a
PID-bound observer before its initial one-attribute Focus read, invalidates synchronously in the callback, and
coalesces notification bursts. Insert has no periodic fallback. Normal/Pending uses a 30-second trust deadline: expiry
blocks synchronously before the observer is rebuilt and one recovery read is issued. Unknown, expired, failed,
registering, recovering, stopped, cancelled, and stale state all keep VIM in Insert mode. Registration failures retry
with exponential delays capped at one minute. See [Secure focus monitoring](secure-focus-monitoring.md).

Regression test `EventTapAccessibilityIsolationTests` calls the event-path check 1,000 times and verifies that the
injected Accessibility access receives zero focus reads.

## Metrics and privacy

`AccessibilityScanInstrumentation` emits Points of Interest:

- `Accessibility Scan` begin/end;
- `First Useful Result`;
- `Cancellation Requested`;
- `Scan Cancelled`;
- `Stale Result Discarded`.

Count-only `os.Logger` fields:

- total duration and first-useful-result duration in nanoseconds;
- visited nodes;
- total AX transport calls and batch calls;
- requested AX attributes across batch calls;
- result count.

No label, title, typed character, menu breadcrumb, identifier, bundle payload, or coordinate is logged. PID and
generation are used for validation but are not emitted by scanner metrics.

## Deterministic verification

CI-safe tests use an internal transport, workspace, clock, controlled continuations, and a synchronization gate.
They do not contact foreign processes or assert scheduler timing.

```bash
xcodebuild test -scheme mauslos -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mauslosTests/AccessibilityScannerConcurrencyTests \
  -only-testing:mauslosTests/LatestScanCoordinatorTests \
  -only-testing:mauslosTests/EventTapAccessibilityIsolationTests
```

The suite proves executor confinement, PID/generation binding, latest-wins, cancellation, value-only results, visible
children beyond index 50, frameless traversal, target re-resolution, hint generation/dedupe, multi-monitor
coordinates, common Hint/Action/Scroll behavior, and fail-closed event-driven secure-focus recovery.

## Real-workload harness

`AccessibilityRealWorkloadHarnessTests` is permission-gated and skipped by default. Run it against an explicit
foreground process:

```bash
TEST_RUNNER_MAUSLOS_AX_PERF_PID=<pid> xcodebuild test -scheme mauslos -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:mauslosTests/AccessibilityRealWorkloadHarnessTests/testExplicitPIDRealWorkload
```

`xcodebuild` forwards only `TEST_RUNNER_`-prefixed variables to the test process (the prefix is stripped; the
test reads `MAUSLOS_AX_PERF_PID`, optional `MAUSLOS_AX_PERF_SCOPE`). It performs five scans and attaches count-only samples to the test result. It has no CI timing threshold; machine,
target state, Accessibility permission, process warm-up, and app workload materially affect latency.

## Instruments protocol

Use a release-like build and Instruments “Points of Interest” plus Time Profiler:

1. grant Accessibility and Input Monitoring to the measured app;
2. record a cold-process activation, a warm-process activation, cancellation during a scan, and a rapid app switch;
3. repeat at least 20 times for Finder/native-simple, a representative Electron app, and Xcode with a real project;
4. inspect `Accessibility Scan`, `First Useful Result`, cancellation, and stale-discard signposts;
5. verify no AX stack for another process is present on the main thread or event-tap callback (own-process calls run
   on main by design, see above);
6. report median/p95, visited nodes, AX/batch calls, requested attributes, result counts, target-app state, hardware,
   and OS build.

Provisional review budgets—not measured success claims:

| Workload | Provisional target |
|----------|--------------------|
| Fresh Hint first frame | <200 ms |
| Native simple p95 | <200 ms |
| Electron p95 | <400 ms |
| Xcode p95 | <800 ms |

Do not mark a budget achieved from unit-test durations or a single harness run.

## Remaining debt and risks

- In-flight synchronous AX calls are not preemptible; only subsequent work and commit are cancellable.
- Since 2026-09-06 target authority requires the exact registered AX node plus a fresh hit-test, which closed the
  identical-metadata replacement found in the 2026-09 performance audit. A provider that reuses
  one AX element for semantically different content still cannot be distinguished.
- Menu traversal has no result, depth or cycle bound (`AccessibilityScanner+Menu.swift`).
- AX observer run-loop sources are added to the **main** run loop in `.defaultMode`; callbacks only emit value
  signals, but delivery pauses while Mauslos's own UI runs a tracking loop.
- The project remains Swift 5 with default MainActor isolation. A forced Swift 6 complete build currently fails in
  pre-existing `App/AccessibilityManager.swift` and test conformances; the Accessibility scanner itself compiles
  through complete checking without a new unchecked escape hatch.
- Provisional latency budgets still require repeatable real-application traces.

## Primary API references

- [Swift SerialExecutor](https://developer.apple.com/documentation/swift/serialexecutor)
- [Actor unownedExecutor](https://developer.apple.com/documentation/swift/actor/unownedexecutor)
- [AXUIElementCopyMultipleAttributeValues](https://developer.apple.com/documentation/applicationservices/1462051-axuielementcopymultipleattribute)
