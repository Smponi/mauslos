# Grid layout cache

> `read_when`: changing Grid geometry, Grid colors or labels, display-size handling, layout caching, or Grid overlay
> construction.

## Decision

`GridLayoutCache` is a `@MainActor` deep module. Its interface accepts a validated `GridLayoutCacheKey`, returns an
immutable `CachedGridLayout`, invalidates all entries synchronously, and exposes count-only metrics for deterministic
verification.

The MainActor is the correct owner because every production call site belongs to the AppKit/SwiftUI Grid presentation
path. Building the default layout is 300 in-process value calculations with no I/O, and the previous implementation
already performed that work synchronously before dispatching only the dictionary write. A separate actor would add
task creation, suspension and Sendable transfer without moving existing work off the render path or increasing useful
parallelism.

## Key identity and valid domain

`GridLayoutCacheKey` is one `Hashable` value containing:

- the exact screen size in AppKit points;
- the column count;
- the row count.

The key initializer accepts only finite, positive screen dimensions, `1...10` columns, and `1...30` rows. The upper
bounds come from the ten column keys/colors and thirty row labels used by the V1 Grid interface. This structurally
prevents division by zero and palette/label indexing outside their domains before a layout can reach the cache.

Screen sizes are not rounded or pixel-normalized. Layout geometry is computed in AppKit points, so two unequal point
sizes can produce unequal cell frames and must remain different keys. A backing-scale change with the same point size
does not change any cached value and intentionally reuses the same entry.

## Hit, miss and invalidation semantics

`layout(for:)` is a synchronous, atomic get-or-insert operation on the MainActor:

1. A hit returns the stored immutable layout.
2. A miss builds exactly once, inserts before returning, then makes that value visible to the next request.
3. `invalidateCache()` removes every entry before returning; there is no delayed write that can repopulate it.

The calls are linearizable in MainActor execution order. `layout → invalidate → layout` therefore builds twice;
`invalidate → layout → layout` builds once and then hits. Requests launched by multiple tasks may arrive in any order,
but each complete operation is serialized and identical keys cannot overlap their build section. Neither operation
suspends or invokes caller code, so reentrancy cannot expose a partial insertion.

## Screen and resolution lifecycle

`GridOverlayWindow` derives the full key from the active `GridConfiguration`. A changed point size, column count or row
count creates a different key and hosting layout. Returning to a previous key reuses its immutable layout until an
explicit invalidation. A live window may retain its already-rendered immutable layout across cache invalidation; the
next cache request is guaranteed to rebuild, and a display-size change necessarily requests its new key.

The cache remains injected into `GridOverlayWindow` with the shared production instance as its default. Grid views
receive only the resulting immutable layout and never start queue or task work while drawing.

## Observability and measurement

The cache exposes a lightweight snapshot of hit, miss, build, invalidation and resident-entry counts to internal tests.
It records no labels, coordinates or per-frame logs. Regression tests use these counts plus returned geometry to prove
single-build, key independence and invalidation ordering without sleeps.

Runtime performance claims remain deliberately narrow:

- before: every cold or pre-insert request allocated and built all cells; asynchronous writes allocated a queue block;
- after: one synchronous build per missing full key; hits perform one MainActor dictionary lookup; invalidation performs
  one synchronous dictionary clear.

CPU time, frame pacing and energy impact require Instruments traces and are not inferred from unit-test duration.
