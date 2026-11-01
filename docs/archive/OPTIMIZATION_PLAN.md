# Accessibility performance plan

> **Archived (historical, 2026-11-01):** the workstreams below are done or tracked elsewhere. Wrong today: "Hint Mode intentionally has no result cache" (prepared hint scans exist since 2026-09-06) and "known app names are an optimization hint" (`KnownElectronApps` is unreferenced). Current contract: [accessibility-scanning.md](../accessibility-scanning.md), [hint-preparation-and-action-streaming.md](../hint-preparation-and-action-streaming.md); open work: [known-issues.md](../engineering/known-issues.md).

> read_when: debugging scan latency, Xcode/native-app lag, changing AX attributes, or the shared
> Accessibility runtime

Goal: keep input and overlay work responsive while bounding synchronous Accessibility IPC. Latency budgets below are
provisional review targets, not measured achievements.

## Status

| Workstream | Status | Evidence |
|------------|--------|----------|
| Dedicated non-MainActor AX executor | Complete | custom serial actor executor; deterministic main-thread regression |
| PID-bound immutable requests | Complete | explicit app/desktop/config/generation/deadline |
| Value-only result seam | Complete | no live AX handles in snapshots or modes |
| Fresh Hint activation | Complete | no result cache; every activation scans current PID-bound AX state |
| Latest-request-wins | Complete | PID + generation + cancellation commit gate |
| Common Hint/Action/Scroll transport | Complete | one scoped scanner and runtime |
| Batch attribute reads | Complete | one multiple-attribute request per visited node |
| Scope-/operation-specific AX attributes | Complete | 1–14 attributes per batch instead of fixed 19; exact matrix/tests |
| Visible/frameless traversal fixes | Complete | regression tests beyond child 50 and through frameless groups |
| Event-driven secure focus | Complete | no 500 ms polling; PID/generation guards; fail-closed recovery tests |
| Privacy-aware signposts and metrics | Complete | duration, first useful, nodes, calls, batches, results, stale/cancel |
| Native/Electron/Xcode p95 validation | Pending | opt-in harness exists; repeatable real-app dataset still required |
| Whole-project Swift 6 migration | Pending | scanner seam clean; pre-existing Core/test debt remains |

Implementation contract: [Accessibility scanning](../accessibility-scanning.md).

## Cost model

Accessibility reads are synchronous cross-process requests. Optimization has four reliable levers:

1. keep every call off latency-sensitive executors;
2. visit fewer nodes;
3. request required attributes in batches;
4. avoid redundant work within each scan without reusing presentation state across activations.

Local subtree fan-out is not assumed to be faster. The target application frequently serializes UI work, so more
workers may only increase contention and weaken ownership. The production runtime uses one serial, user-initiated
executor until real traces justify a different bound.

## Delivered architecture

### Confinement

`AccessibilityRuntime` owns one serial queue shared by scanner and AX observer. `SystemAXNode` retains live handles
only on that actor. MainActor controllers receive `ScanSnapshot` values.

### Request capture

Each mode captures `NSWorkspace.frontmostApplication` once through `WorkspaceApplicationProviding`. The request
freezes PID, bundle identifier, screen frames, scan scope, limits, generation, and two-second deadline.

### Batching

`SystemAccessibilityTransport.snapshot(of:using:)` accepts a semantic `AXAttributePlan`. Scan plans compose the
seven-attribute traversal base with only Hint, Action, optional experimental, or Scroll fields. Menu discovery,
Focus, and the two target-resolution paths use dedicated plans. The exact matrix is documented in
[Accessibility attribute profiles](../accessibility-attribute-profiles.md). Action names are still queried only when
candidate logic needs them and cached for that node.

Batching reduces API crossings; specialization reduces values requested and materialized within each batch. Metrics
count total calls, batch calls, and requested attributes separately. Do not infer a fixed per-call or per-attribute
IPC cost without Instruments data.

### Traversal bounds

- Hint/Action: configured depth, maximum 300 results.
- Scroll: depth 25, maximum 50 results.
- non-empty visible children take priority over the complete child list;
- no first-50 child truncation;
- frameless containers remain traversable;
- display clipping rejects off-desktop positioned targets;
- leaf roles stop recursion;
- web wrappers preserve depth only within web content;
- visited-node identity prevents cycles.

### Hint freshness

Hint Mode intentionally has no result cache. Every activation scans current PID-bound AX state before rendering.
This trades the former cached-first-frame target for correctness when apps omit scroll or layout notifications.

### Secure focus

`SecureFocusMonitor` owns the observer, PID/generation identity, focused-role refresh, coalescing, trust deadline, and
retry policy behind a synchronous value-only decision. Stable Insert performs no periodic role reads. Stable active
Normal/Pending replaces the former 500-ms loop with a 30-second fail-closed watchdog, bounding lost-notification
recovery to at most two health reads per minute. Observer events refresh immediately; registration failures back off
to a one-minute cap. The current AX-01 path requests only the Role attribute. See
[Secure focus monitoring](../secure-focus-monitoring.md).

### Electron

When enabled, browser accessibility attributes are set once per PID/bundle identity on the confined executor.
`AXWebArea` traversal uses web-specific wrapper-depth behavior. Known app names are an optimization hint, never a
source of target identity.

### Observability

Points of Interest delimit total scan and first useful result. Count-only logger fields permit correlation with
visited nodes and transport calls. Cancellation and stale discard have explicit events. Sensitive AX content is
never logged.

## Provisional budgets

| Workload | Target |
|----------|--------|
| Fresh Hint first frame | <200 ms |
| Native simple p95 | <200 ms |
| Electron p95 | <400 ms |
| Xcode p95 | <800 ms |

These budgets require at least 20 representative samples per workload, documented hardware/OS/target state, and
separate cold/warm runs. Unit-test wall time is not product latency.

## Measurement gate

Before claiming or tuning a regression:

1. reproduce using the opt-in explicit-PID workload harness;
2. record Points of Interest and Time Profiler traces;
3. verify no AX stack on the main thread or event-tap callback;
4. compare p50/p95 plus visited nodes, AX calls, batch calls, requested attributes, and results;
5. inspect target-app state—open menus, large trees, and Electron accessibility warm-up matter;
6. keep the workload real; do not optimize a synthetic tree at the expense of Finder, Electron, or Xcode.

Detailed commands and Instruments procedure: [Accessibility scanning](../accessibility-scanning.md).

## Next work, in evidence order

1. Establish native-simple, Electron, and Xcode baselines on representative hardware.
2. Identify whether p95 is dominated by node count, individual target stalls, or rendering.
3. Consider adaptive per-role traversal limits only when traces show a stable waste pattern.
4. Consider incremental subtree invalidation only if observer notifications can identify changes reliably.
5. Consider streamed first-frame results only with a single centralized partial-state owner.
6. Consider bounded parallel AX requests only if target-side traces show independent service capacity.

## Guardrails

- No `Task.detached`, task group, or global queue around a MainActor-bound scanner.
- No `@unchecked Sendable` wrapper around live AX/CF handles.
- No mode-owned Accessibility transport.
- No frontmost-app lookup inside scanner recursion.
- No cached live target used as an action capability.
- No fixed latency success claim without real-workload p95 evidence.
- Keep event-tap callbacks free of AX calls and waiting.
