# Action Search Pipeline

> `read_when`: changing Action Mode search, fuzzy ranking, query cancellation, Action search metrics, or the Action
> overlay result lifecycle.

## Scope and measured workload

`ActionModeController` is the only production query caller. A captured Action scan is bounded to 300 targets, the
overlay renders at most 100 matches, and each candidate contributes a title plus optional description and breadcrumb.
Input is coalesced without a fixed delay; cumulative scan batches become searchable before discovery finishes. The relevant measurement points are therefore:

- index preparation: candidates, normalized fields, and normalized characters once per scan snapshot;
- query work: evaluated candidates, matched candidates, ranking comparisons, and materialized matches;
- executor placement: candidate evaluations observed on the main thread;
- lifecycle: started, cancelled, stale, and committed query generations;
- end-to-end search intervals in Instruments Points of Interest.

These are operational counts and trace points, not claims about CPU percentage or wall-clock latency. Real latency
claims require release-build Instruments samples with representative native, Electron, and Xcode Action snapshots.

## Owner and seam

`LatestActionSearchCoordinator` is the MainActor lifecycle owner. Its small interface replaces candidates, submits a
query, cancels the session, and drains outstanding work. It owns data/query generations, task handles, and the sole UI
commit gate.

`ActionSearchWorker` owns the immutable normalized index on one dedicated serial `userInitiated` executor. The worker
is a pure value pipeline: `ActionItem` values in; `ActionSearchResponse` values out. It owns no window, controller,
Accessibility handle, settings object, or global singleton. Production and deterministic tests use the same
coordinator interface; injected operations are an internal test seam.

The seam is intentionally above matching, ranking, cancellation checkpoints, and metrics. Callers do not coordinate
worker state or sort results themselves.

## Identity and commit semantics

Every request carries both identities:

- `dataGeneration`: the candidate snapshot installed for the active Action session;
- `queryGeneration`: the latest query within that data generation.

Replacing candidates or cancelling advances both identities and cancels the current task. Submitting a query advances
only the query identity. A worker response is eligible to commit only when both identities still equal the
coordinator's current values and the task itself is not cancelled. A stale or cancelled response is discarded even if
its operation ignores cancellation and returns after a newer response.

Queries received while index preparation is in flight replace one pending query value. When preparation completes,
the coordinator starts only that latest value. An older query can therefore be overtaken without an empty-result
commit or a stale overwrite.

## Matching and ranking invariants

- Matching and score calculation are unchanged: title, description, and half-weight breadcrumb; title wins equal
  field scores; the first matching subsequence and existing bonuses/penalties remain intact.
- Equal final scores use original candidate order as the explicit deterministic tie-break.
- Empty query returns menu candidates first, preserving original order within menu and hint groups.
- Empty candidates return an empty response without special caller behavior.
- Static lowercase character arrays are built once per data generation on the search executor.
- Query scoring computes field scores without retaining index arrays. Only the bounded winning Top-100 candidates
  materialize highlight indices.
- Ranking retains at most 100 candidates in a worst-first heap, then sorts only that bounded set for display.
- Cancellation and identity checkpoints occur during candidate traversal and before response construction. Chunked
  actor yields permit a newer query to enter the actor and supersede older work.
- Different query requests share only the immutable index; accumulators and metrics are request-local values.

## UI lifecycle

Activation shows the search overlay immediately. Every cumulative scan snapshot replaces the search index using the
latest query. Available matches remain actionable while `isLoading` tracks scan completion; a footer indicates ongoing
discovery. Selection follows surviving target identity across batches. Query changes revoke old match selection
immediately, and removed targets cannot execute. Deactivation invalidates identities and cancels producers before
closing overlays. The nonactivating Action panel takes keyboard focus without activating Mouseless; AppKit owns native
query editing and event-tap routing passes keyboard events through. Result click closures retain item/query identity, then resolve the current row at execution.
`drain()` joins scan producers, scheduled query work, search and action effects.
See [preparation and streaming](hint-preparation-and-action-streaming.md) for execution and delivery contracts.

## Observability

Each executed worker query emits one begin/end Points-of-Interest interval with count-only fields. No candidate text,
query text, breadcrumb, identifier, or per-candidate event is logged. Returned metrics make executor placement and
allocation/ranking bounds deterministic in tests without production log volume.

## GPU decision

Metal is rejected for this workload. The hard production bound is 300 short, variable-width strings; fuzzy matching
contains data-dependent branches, early exits, Unicode normalization, and a small Top-100 selection. GPU upload,
buffer encoding, kernel dispatch, result readback, and a second ownership domain would dominate this amount of CPU
work and complicate cancellation. The dedicated CPU actor removes UI contention while preserving simple value
ownership. Reconsider only if real Action snapshots materially exceed the bound and Instruments identifies matching,
not scanning or rendering, as the dominant cost.

## Migration and rollback

No persisted data or user-visible ordering contract changes. Rollback is local: reconnect the controller to the former
synchronous matcher and remove the coordinator/worker files. No schema, cache migration, or global runtime teardown is
required.
