# Accessibility scanning: future strategy

> read_when: current real-workload traces miss latency budgets, evaluating alternate macOS UI discovery, or changing
> the scanner result model

**Status 2026-11-01:** parts of rungs 2 and 3 have landed — idle *prepared hint scans* (a bounded, invalidated value
preparation, [contract](hint-preparation-and-action-streaming.md)) and *Action streaming* (cumulative snapshots from
one scanner-owned stream). Hint Mode still commits complete snapshots. The remaining ladder is still a plan.

The current baseline is a PID-bound, value-only scanner on one serial Accessibility executor. Start with
[Accessibility scanning](accessibility-scanning.md) and its measurement protocol. This document lists possible next
steps; none is approved without workload evidence.

## Current constraints

- AX attribute/action APIs are synchronous cross-process calls.
- Target applications can service Accessibility work on latency-sensitive UI paths.
- Live AX handles are confined and intentionally non-Sendable.
- Hint, Action, and Scroll share traversal, transport, cancellation, and metrics.
- Hint and Scroll accept complete value snapshots; Action consumes one scanner-owned cumulative stream.
- A running system call cannot be preempted, but stale commits are forbidden.

Any future design must preserve those ownership and event-tap guarantees.

## Decision ladder

### 1. Tune traversal from traces

Lowest-risk option. Correlate p95 with visited nodes, roles, batch-call counts, and first-useful-result. Potential
changes include role-specific depth, viewport-aware child selection, or further profile specialization supported by
measured consumption evidence. Scope-/operation-specific attribute profiles are already the baseline.

Acceptance criteria:

- a repeatable real-app trace identifies wasted work;
- behavior tests cover the role/tree shape;
- Hint/Action/Scroll do not fork separate transports;
- no arbitrary prefix drops visible descendants.

### 2. Incremental value snapshots

Keep a PID/window-keyed value index and update affected subtrees after AX notifications.

Hard parts:

- notifications do not always identify a sufficient changed root;
- Electron trees can rebuild identities wholesale;
- missed notifications must not leave actionable stale targets;
- window/display changes require coherent generation invalidation.

Treat the index as a presentation optimization only. Actions must still resolve live targets just in time.

### 3. Progressive first frame

A centralized scanner-owned stream could publish a bounded first batch and a complete snapshot. This may reduce
visible latency when total scan time is unavoidable.

Required design work:

- one partial-state coordinator with PID/generation semantics;
- deterministic replacement and hint-code stability;
- cancellation that removes every partial commit capability;
- overlays that avoid label reshuffling;
- metrics separating first frame, first useful target, and completion.

Do not add independent streams to each mode.

### 4. Bounded parallel transport

Not a default optimization. More callers can contend on the same target application's UI thread and complicate AX
ownership. Evaluate only if Instruments shows long independent branches serviced concurrently by the target.

A viable experiment would:

- keep a single module and strict small bound;
- use isolated per-worker transports without sharing live handles;
- preserve deterministic result order;
- measure target-app CPU/main-thread impact, not just Mouseless wall time;
- compare p50/p95 across native-simple, Electron, and Xcode workloads.

### 5. Alternate discovery sources

Window Server data can help with window geometry, not semantic controls. Screen capture plus OCR/computer vision can
find visual targets but introduces Screen Recording permission, sensitive pixels, model/runtime cost, and weaker
action identity. Use only as an explicit fallback product feature—not a silent replacement for AX.

## Rejected shortcuts

| Shortcut | Why rejected |
|----------|--------------|
| `Task.detached` around an implicitly MainActor scanner | Does not move isolated calls off that actor |
| `DispatchQueue.global` around the old live object graph | Loses ownership without creating a coherent module |
| More `@unchecked Sendable` wrappers | Makes compiler guarantees disappear at the exact CF boundary |
| One scanner per mode | Duplicates AX policy and lets correctness drift |
| Store live AX targets in cache | Stale cross-process capability and lifetime risk |
| Trust cached coordinates for actions | Can act on the wrong control after layout/app changes |
| Synthetic timing-only benchmarks | Do not represent target-app AX behavior |

## Evaluation record

For every experiment, record:

- app and representative state;
- hardware and macOS build;
- cold/warm target-process state;
- 20+ sample p50/p95 for total and first useful result;
- visited nodes, AX calls, batch calls, requested attributes, result count;
- target-app and Mouseless main-thread effects;
- cancellation/app-switch behavior;
- semantic regressions in hint generation, dedupe, coordinates, actions, and scroll selection.

The provisional budgets remain: fresh Hint first frame/native-simple p95 <200 ms, Electron p95 <400 ms, and Xcode
p95 <800 ms. They are targets until measured.
