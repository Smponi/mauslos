# Architecture Overview

Read when: changing V1 mode routing, experimental VIM policy, Accessibility scanning, overlays, settings, permissions,
or concurrency boundaries.

Mouseless is a native macOS event interceptor and input synthesizer. Its three system boundaries are:

1. global keyboard input through `CGEventTap`;
2. mouse synthesis through `CGEvent`;
3. third-party UI analysis through `AXUIElement`.

## Product boundary

V1 core comprises Hint, Grid, Action, Scroll, and `MouselessRuntime`. VIM remains code-complete enough for continued
experimentation but is not a V1 production capability: fresh settings default it off, Settings presents an explicit
experimental warning, and a stored opt-in remains opt-in. COR-01 (duplicate VIM effects) is intentionally not repaired
in the V1-core stream; it is a mandatory V2 release gate.

## Runtime flow

```mermaid
flowchart TD
    Runtime["MouselessRuntime<br/>transactional start + quiesce/drain"] --> Tap["EventTapManager"]
    Runtime --> Cache
    Runtime --> Presentation["Debug + VIM presentation"]
    Keys["Keyboard input"] --> Tap
    Tap -. explicit experimental opt-in .-> VIM["VIMModeController<br/>default off; cached secure-focus state only"]
    Tap --> Hint["HintModeController"]
    Tap --> Action["ActionModeController"]
    Tap --> Scroll["ScrollModeController"]
    Tap --> Grid["GridModeController"]

    Hint --> Coordinator["LatestScanCoordinator<br/>PID + generation"]
    Action --> Coordinator
    Scroll --> Coordinator
    Cache["HintCacheManager"] --> Coordinator

    Coordinator --> Request["ScanRequest<br/>immutable PID, desktop, config,<br/>generation, deadline"]
    Request --> Scanner["AccessibilityScanner actor"]
    Observer["SystemAccessibilityObserver"] --> Queue["one shared serial<br/>Accessibility executor"]
    Scanner --> Queue
    Queue --> Transport["SystemAccessibilityTransport"]
    Transport --> Target["Target application AX tree"]

    Scanner --> Snapshot["ScanSnapshot<br/>Sendable value data only"]
    Snapshot --> Coordinator
    Coordinator --> UI["MainActor UI state"]

    UI --> Resolve["perform/validate<br/>just-in-time target resolution"]
    Resolve --> Scanner
    Tap --> Session["InteractionSession<br/>sole drag lifecycle owner"]
    Session --> Poster["SystemDragEventPoster<br/>stateless CGEvent adapter"]
    Tap --> Mouse["MouseController<br/>movement + clicks"]
    Poster --> System["macOS"]
    Mouse --> System
```

Grid mode is geometric and does not use Accessibility. Hint, Action, Scroll, cache refreshes, secure-focus reads, and
AX observation share the same Accessibility runtime instead of owning divergent AX transports.

## Grid cache concurrency boundary

`GridLayoutCache` is a synchronous `@MainActor` deep module because every production call site is in the AppKit/SwiftUI
Grid presentation path. Its validated `GridLayoutCacheKey` contains the exact screen size in points, columns, and rows.
The valid V1 domain is a finite positive size, 1...10 columns backed by Grid keys/colors, and 1...30 rows backed by Grid
labels.

Get-or-insert and whole-cache invalidation are linearizable in MainActor execution order. A miss builds and inserts one
immutable layout before returning; a hit performs one dictionary lookup; invalidation clears synchronously. There is no
Dispatch queue, delayed write, suspension, lock, or unchecked Sendable escape. Concurrent caller tasks serialize at
the owner, so the same key cannot build twice within one cache generation.

`GridOverlayWindow` receives the cache through its initializer, compares the complete key before recreating its hosting
view, and passes immutable layout values into SwiftUI. Exact point sizes are not normalized: different point geometry
gets a different key, while a backing-scale-only change reuses values that are identical in AppKit coordinates. Full
contract and measurement limits: [Grid layout cache](docs/grid-layout-cache.md).

## Interaction lifecycle

`InteractionSession` owns the drag state machine on the MainActor. Hint and Grid publish selection/cancellation intent;
they never post mouse down/up and retain no drag flag. Successful sessions are ordered `down, dragged*, up`. Begin, end,
and cleanup are idempotent, and state survives a failed up-event creation so a later terminal callback can retry cleanup.

App disable, event-tap failure/invalidation, Accessibility revocation, sleep, termination, incompatible mode entry, and
owner deinitialization all converge on the same cleanup path. Full contract and trigger matrix:
[Interaction session lifecycle](docs/interaction-lifecycle.md).

`MouselessRuntime` is the enabled-resource owner above input, cache, and presentation. It activates the event tap last,
quiesces all producers before awaiting AX-backed work, and publishes disabled only after observer/task drain. A failed
drag release remains a non-running failed state with retry ownership. Full contract:
[Runtime lifecycle](docs/runtime-lifecycle.md).

VIM has a second gate inside the running input session. The controller factory is lazy. With the preference off, no VIM
controller, focus monitor, recovery task, workspace observer, wake observer, or leader timer exists. A live opt-in
creates and activates one set; disable synchronously removes observers/cancels work and asynchronously drains the retired
controller through the runtime settings-change path.

## Accessibility concurrency boundary

### Before

```text
MainActor controller
  -> Task / TaskGroup / Task.detached
     -> scanner type implicitly MainActor because SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor
        -> synchronous recursive AX IPC
        -> live AXUIElement references returned to UI/cache
```

Task syntax did not create an isolation boundary. Calls to the implicitly isolated scanner could hop back to the
MainActor, so blocking AX work competed with overlays and the global input path.

### After

```text
MainActor
  -> capture frontmost application once
  -> construct immutable ScanRequest
  -> LatestScanCoordinator
     -> AccessibilityScanner custom SerialExecutor
        -> all synchronous AX transport calls
        -> ScanSnapshot values
     -> PID + generation + cancellation validation
  -> small value-only UI/cache state
```

`AccessibilityScanner` is an actor whose `unownedExecutor` is a dedicated `DispatchSerialQueue`. The same queue
confines observer setup and teardown. Live `AXUIElement`, `AXObserver`, `CFRunLoopSource`, and `Unmanaged`
storage never cross that boundary.

### Why one serial executor

AX calls are synchronous cross-process requests. The target app often must service them on its own UI thread.
Parallel subtree workers can therefore increase queueing, target-app contention, cancellation complexity, and live
handle ownership without guaranteeing throughput. One user-initiated serial executor provides:

- deterministic ownership for non-Sendable AX handles;
- no blocking work on the MainActor or Swift cooperative global executor;
- one cancellation checkpoint sequence;
- stable batching and traversal order;
- shared back-pressure across Hint, Action, Scroll, focus, and observation work.

Bounded parallelism should only be reconsidered after real application traces demonstrate independent target-side
capacity. See [Accessibility scanning](docs/accessibility-scanning.md).

## Request, snapshot, and action ownership

`ScanRequest` binds:

- explicit target PID and optional bundle identifier;
- immutable display frames and desktop union captured on the MainActor;
- immutable scope and scan limits;
- monotonically increasing generation;
- optional monotonic deadline.

The scanner never asks `NSWorkspace.frontmostApplication` itself. `ScanSnapshot` and `TargetSnapshot` contain
only value data: PID, stable identity hints, role, optional identifier/frame, generated hint, and presentation
metadata. No live AX reference enters a mode controller or cache.

`LatestScanCoordinator` permits a commit only when request PID, result PID, request generation, current generation,
and cancellation state still agree. Cancellation cannot interrupt a synchronous AX call already executing because
the system API has no cancellation primitive; it stops at the next boundary and always prevents a stale commit.

Immediately before a click, menu action, drag completion, or scroll selection, the scanner creates a fresh
application element for the recorded PID, resolves the target by menu path or hit-test plus stable identity, validates
role/identifier/frame, and only then performs the action or returns a current frame.

## Traversal invariants

- `AXVisibleChildren` is preferred whenever non-empty; no arbitrary first-50 child prefix exists.
- A frameless container is traversed. Only the container itself is ineligible as a positioned target.
- Cycles are rejected through an actor-confined visited set.
- Operation-specific batch attribute plans populate internal node snapshots; the cache key is node plus plan and
  actions are cached separately per node during a scan.
- Web-area depth treats Chromium wrapper groups specially; native containers count normally.
- Results are deduplicated, clipped to the captured display snapshot, bounded by scope, then assigned hints.

## Event-tap invariant

The event callback performs zero AX calls. When experimental VIM is explicitly enabled, secure-field detection is refreshed asynchronously on the shared
Accessibility executor and exposed as a one-second MainActor cache. Missing or expired state fails safe to Insert
mode. The AX observer callback only schedules a value-free notification; it does not inspect the callback element.

## SwiftUI and AppKit boundaries

SwiftUI owns settings and view composition. AppKit is limited to:

- overlay and settings `NSWindow` hosts;
- `NSStatusItem`, notifications, and app lifecycle;
- `CGEventTap`;
- the narrow Accessibility runtime;
- launch-at-login integration.

Pass value state into SwiftUI. Do not leak `NSWindow`, `NSStatusItem`, or AX handles across unrelated modules.

## Permissions and security

- Accessibility permission is required for event taps and AX IPC.
- Input Monitoring is a separate TCC permission for global input.
- App Sandbox remains disabled because Mouseless performs cross-process Accessibility IPC.
- Secure Input can disable event interception; Mouseless cannot bypass that system restriction.
- Logs and signposts expose counts and durations only—never labels, typed input, menu paths, or coordinates.

## Project structure

```text
mouseless/
├── Accessibility/            # Request/snapshot API, serial scanner, transport, observer, metrics, latest-wins
├── App/                      # Lifecycle, notifications, launch at login, settings window
├── Core/                     # Event tap, routing, mouse synthesis, settings, logging, DI protocols
├── HintMode/                 # Value projections, cache, UI watcher, controller, overlay
├── ActionMode/               # Value mapper, controller, fuzzy matcher, overlay
├── ScrollMode/               # Common scanner consumer, selection/highlight UI
├── GridMode/                 # Geometry-only grid state and overlay
├── VIM/                      # Experimental V2 state, cached focus state, indicator; default off
├── UI/                       # Settings and onboarding views
└── Resources/                # Assets and Info.plist
```

## Dependency injection

Production uses `AccessibilityRuntime.shared`. Tests inject:

- `AccessibilityTransport` for synchronous AX behavior;
- `AXAttributePlan` for deterministic scope-/operation-specific materialization at that transport seam;
- `AccessibilityScanClock` for monotonic time;
- `AccessibilityAccessing` for async scans, focus reads, and actions;
- `WorkspaceApplicationProviding` for a single frontmost-app snapshot;
- existing mouse, settings, and mode protocols.

Grid presentation separately injects `GridLayoutCache` into `GridOverlayWindow`; tests instantiate isolated cache
owners and verify behavior through atomic layout/invalidation operations plus count-only metrics.

The transport is internal. Mode code depends only on the small value-oriented async interface.

## Swift concurrency status

The Accessibility module is written for Swift 6 complete concurrency checking and introduces no
`@unchecked Sendable` escape hatch. The project still compiles in Swift 5 mode with default MainActor isolation.
Forcing Swift 6 complete checking currently exposes pre-existing debt in `Core/AccessibilityManager.swift` and
some test conformances. That migration is separate; do not infer whole-project Swift 6 compliance.

## References

- [Accessibility scanning and measurement](docs/accessibility-scanning.md)
- [Grid layout cache](docs/grid-layout-cache.md)
- [Quartz Event Services](https://developer.apple.com/documentation/coregraphics/quartz-event-services)
- [AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement)
- [Swift SerialExecutor](https://developer.apple.com/documentation/swift/serialexecutor)
- [AXUIElementCopyMultipleAttributeValues](https://developer.apple.com/documentation/applicationservices/1462051-axuielementcopymultipleattribute)
