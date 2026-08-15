# Runtime lifecycle

> `read_when`: changing app enable/disable, live settings propagation, experimental VIM opt-in, event-tap ownership,
> mode teardown, Accessibility observation, background scans, movement/scroll timers, overlays, drag cleanup, startup
> failure handling, sleep, or termination.

## Decision

`MouselessRuntime` is the sole application-runtime lifecycle module. `AppDelegate` owns only application-wide triggers
and asks the runtime to start, stop, or synchronously quiesce for process termination. It does not coordinate the event
tap, cache, modes, observers, timers, overlays, or drag state separately.

The external interface stays small:

```swift
@MainActor
final class MouselessRuntime {
    private(set) var state: MouselessRuntimeState
    func start() async -> MouselessRuntimeStartResult
    func stop(reason: MouselessRuntimeStopReason) async -> MouselessRuntimeStopResult
    func settingsDidChange() async
    func quiesceForTermination()
}
```

`start()` and `stop(reason:)` are idempotent target-state operations. A successful return from `stop` means all owned
tasks have drained and all observer removals have completed. `quiesceForTermination()` performs the synchronous,
security-critical phase only because `applicationWillTerminate` cannot wait for asynchronous work without blocking the
MainActor.

Runtime destruction has the same synchronous fail-closed fallback as termination. It seals input, cancels producers,
releases an active drag, removes synchronous observers, and hides presentation; normal disable remains the only path that
also promises a complete asynchronous drain.

## Ownership tree

```text
AppDelegate
  -> MouselessRuntime
       -> input session (EventTapManager)
            -> CGEvent tap + run-loop source
            -> Hint/Grid/Action/Scroll mode controllers and overlays
            -> mode scan, selection, validation, execution, and delayed-effect tasks
            -> movement/scroll vectors, display timer, pending gg state
            -> VIM controller, leader timer, workspace/wake observers, SecureFocusMonitor (explicit opt-in only)
            -> InteractionSession (sole synthesized drag owner)
            -> transient MouseController movement/scroll state
       -> HintCacheManager
            -> workspace activation observer and delayed activation work
            -> LatestScanCoordinator
            -> UIChangeWatcher debounce and structural AX observation
       -> runtime presentation
            -> debug status overlay
            -> VIM indicator
```

`AppDelegate` continues to own the menu/popover, application-wide Accessibility permission observation, and application
termination trigger. Those resources exist whether Mouseless is enabled or disabled and therefore do not belong to a
running session.

## State machine

```text
disabled -- start --> starting -- all required resources acquired --> running
   ^                    |                                         |
   |                    +-- start failure --> rollback ------------+
   |                                                              |
   +------ stop complete <-- stopping <-- stop --------------------+
                              |
                              +-- drag-up failure --> failed -- retry stop --> disabled
```

- Only `running` means enabled.
- `starting`, `stopping`, unknown, and failed-start paths never expose a running event tap as enabled UI state.
- Repeated `start` while running and repeated `stop` while disabled are no-ops.
- Concurrent stop requests join one single-flight teardown. No caller can observe `disabled` before the first drain
  finishes, and resources are quiesced only once.
- Runtime generation changes before teardown. Late callbacks from an earlier generation cannot commit state, show UI,
  post a delayed click, restart a timer, or begin new AX work.
- A new start cannot acquire resources until a previous stop has drained.
- `failed(.interactionReleaseFailed)` is non-running: the tap and all producers are stopped, presentation is hidden,
  and the input owner is retained solely so a later stop can retry the mouse-up.

## Transactional start

Construction is side-effect free. Start acquires resources in this order:

1. enter `starting` with a new generation;
2. create one input session and attach delegates, without activating VIM or other observers in initializers;
3. start the cache workspace/UI observation and initial latest-wins scan;
4. start input internals fail-closed, then install and enable the event tap as the final input capability;
5. show runtime presentation;
6. publish `running`.

VIM is not part of required startup acquisition. Its controller factory stays dormant when the preference is off, so
fresh/default settings start no VIM focus observer, recovery task, workspace/wake observer, or leader timer.

Any failure disables/removes the event tap first, invalidates the generation, cancels acquired resources in reverse
ownership order, drains their tasks and AX observer removals, hides presentation, discards the failed input session,
and returns a failure while leaving runtime state `disabled`. Partial state is never reported as running.

Secure-focus observer registration failure is not a runtime-start failure: ENE-02 deliberately remains fail-closed and
uses bounded recovery. Event-tap creation failure is fatal because input interception was not acquired.

## Live experimental-VIM preference changes

`AppDelegate` converts the VIM settings notification into `MouselessRuntime.settingsDidChange()`. The runtime forwards
it only while running. `EventTapManager` then reconciles desired state with owned state:

- off + absent: no-op;
- on + absent: build and activate one controller;
- on + active: no-op;
- off + active: deactivate, detach, then await its drain.

Presentation refresh follows input reconciliation. This ordering prevents an indicator from presenting a VIM state
whose focus/workspace resource graph has not reached the requested state.

## Deterministic stop

Stop has two phases behind one async interface.

### 1. Quiesce before the first suspension

1. publish `stopping` and invalidate the runtime generation;
2. disable the event tap, clear its invalidation callback, and remove its run-loop source;
3. invalidate all delayed callbacks and cancel delayed click/action work;
4. clear movement/scroll vectors and pending `gg`, cancel the display timer, stop scrolling, and cancel transient mouse
   position work;
5. deactivate every mode controller, not only the mode enum's current value; cancel scan/selection/validation/execution
   tasks, timers, app-switch observers, and dismiss overlays without teardown animation; superseded Action and Scroll
   AX operations remain in per-controller task registries until drain joins them;
6. deactivate VIM; cancel its leader timer, workspace/wake observers, secure-focus registration/read/retry/watchdog work,
   and invalidate trusted focus state;
7. invoke `InteractionSession.cleanup(reason:)` exactly once after new input and mode work is impossible;
8. synchronously remove the cache workspace observer, invalidate its PID/cache/generation, cancel activation/debounce/scan
   tasks, and request structural observer removal;
9. hide runtime presentation.

### 2. Drain

Join every task handle captured by quiesce, including cooperative scan cancellation and AX observer teardown. A synchronous
AX call already executing cannot be preempted; cancellation stops at its next boundary, while generation guards remove
commit capability immediately. `stop` returns and publishes `disabled` only after the joins complete. Consequently no
later AX reads, cache scans, observer callbacks, mode commits, or UI resurrection can originate from the stopped
generation.

Cache activation delays and structural-observer registration/stop tasks are retained when replaced, rather than losing
their handles. The event-tap C invalidation callback targets a Sendable relay and schedules controller/UI teardown back
onto MainActor; it never calls MainActor state directly from an unspecified callback executor.

## Drag safety

`InteractionSession` remains the only drag state owner. Stop disables the tap and cancels producers before asking the
session for one cleanup `leftMouseUp` at the last successfully posted point and owned modifiers. A successful release
clears state, so repeated stop, rollback, invalidation, deinit, or termination paths cannot post a second successful up
event.

If event creation fails, the session retains ownership for a later cleanup retry. The input session must not be
discarded while it still owns an unreleased drag; the runtime publishes `failed(.interactionReleaseFailed)` and the tap
nevertheless remains disabled. A retrying stop attempts the release again. No AppDelegate or runtime presentation code
posts mouse events.

## MainActor and Accessibility concurrency

- Runtime state transitions, mode state, AppKit observers/windows, event-tap source ownership, and drag ownership are
  MainActor-confined.
- Event-tap callbacks perform no Accessibility calls and read only current value state.
- Scan, focus, target-resolution, and AX observer setup/teardown continue through `AccessibilityRuntime`'s one custom
  serial executor. No new queue, `Task.detached`, or live AX handle crosses the seam.
- Cancellation is immediate at the commit seam; drain awaits the actor-confined operation so successful disable has a
  stronger no-background-work postcondition.

## Verification contract

Deterministic adapters at the runtime seam record resource acquisition, quiesce, drain, and presentation. Controller
tests cover owned timers/tasks/observers and the real generation guards. Required regressions prove:

1. cache workspace/UI observation and pending scans stop and drain;
2. input timers, modes, validation, delayed work, and VIM focus observation stop and drain;
3. repeated stop is idempotent;
4. stop followed by start owns exactly one resource set;
5. a partial start failure rolls back to disabled;
6. app/mode callbacks from a stopped generation cannot commit or show UI;
7. active drag cleanup posts exactly one up;
8. counters show no post-disable AX read or cache-scan trigger;
9. normal enable and mode operation remains available.
10. fresh/default VIM remains resource-free, stored opt-in survives loading, and opt-in/disable/re-enable owns one
    resource set per enabled generation.

Observability reports lifecycle transitions plus resource/task/observer counts only. It makes no synthetic CPU or energy
claim.
