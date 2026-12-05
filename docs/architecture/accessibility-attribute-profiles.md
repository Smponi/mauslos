# Accessibility attribute profiles

> read_when: changing AX attributes, traversal candidate rules, menu discovery, focused-element reads, target
> resolution, scan metrics, or the Accessibility transport seam

## Decision

`AXUIElementCopyMultipleAttributeValues` remains the single batch read for a node, but the batch is described by an
immutable `AXAttributePlan` selected from the scanner operation. Callers choose a semantic purpose; only the plan
module owns concrete AX attribute names, ordering, profile composition, and requested-attribute counts.

This keeps the transport seam small:

```swift
func snapshot(of node: Node, using plan: AXAttributePlan) -> AXNodeSnapshot<Node>?
```

Rejected shapes:

- caller-provided `[CFString]`: leaks AX schema knowledge through every traversal and operation;
- one Boolean such as `includeMenuAttributes`: cannot express focus, scroll, or target-resolution needs and becomes
  an invalid-combination interface;
- one transport method per scope: duplicates decoding, defaults, instrumentation, and ownership rules.

## Invariants

1. Live `AXUIElement` values remain confined to the scanner's custom serial executor.
2. Plans and public scan results carry no live AX handle. Internal node snapshots retain handles only on the scanner
   executor. Exact screen targets are retained for four sessions; one speculative preparation has 30-second eligibility.
3. Attribute order is deterministic and centrally owned so batch values decode against the exact requested names.
4. Missing/unsupported attributes preserve safe defaults in `AXNodeSnapshot`. Visible children retain availability:
   `nil` means unavailable; an empty array means no visible descendants to traverse.
5. Scan snapshot caching is keyed by node plus plan. A snapshot materialized for one purpose cannot satisfy a richer
   purpose accidentally.
6. Scope profiles compose with the traversal base before the single batch call. Profile specialization does not add
   another IPC crossing per visited node.
7. Action-name lookup remains lazy and separately cached because AX actions are not attributes.
8. Cancellation/deadline checkpoints, result ordering, PID/generation binding, and latest-wins commit validation do
   not move across the transport seam.
9. Metrics count both batch calls and requested attributes. Counts contain no labels, identifiers, paths, or
   coordinates.
10. Focus reads bind the application PID before resolving its focused element; one app-switch generation cannot read
    or authorize another application's focus.

## Attribute matrix

`Geometry` means `AXFrame`, `AXPosition`, and `AXSize`; `Label` means `AXDescription`, `AXTitle`, and `AXValue`;
`Scrollbars` means vertical and horizontal scrollbar attributes; `Shortcut` means command character and modifiers.

| Profile / operation | Role | Subrole | Geometry | Hidden | Children | Visible children | Label | Identifier | Enabled | Focusable | DOM classes | Scrollbars | Shortcut | Total |
|---------------------|------|---------|----------|--------|----------|------------------|-------|------------|---------|-----------|-------------|------------|----------|-------|
| Traversal base | yes | — | yes | yes | yes | yes | — | — | — | — | — | — | — | 7 |
| Hint scan, standard | yes | yes | yes | yes | yes | yes | yes | yes | — | — | — | — | — | 12 |
| Hint scan, experimental | yes | yes | yes | yes | yes | yes | yes | yes | — | yes | yes | — | — | 14 |
| Action scan, standard | yes | yes | yes | yes | yes | yes | yes | yes | — | — | — | — | — | 12 |
| Action scan, experimental | yes | yes | yes | yes | yes | yes | yes | yes | — | yes | yes | — | — | 14 |
| Action menu discovery | yes | yes | — | yes | yes | — | yes | yes | yes | — | — | — | yes | 11 |
| Scroll scan | yes | yes | yes | yes | yes | yes | yes | yes | — | — | — | yes | — | 14 |
| Focus role | yes | — | — | — | — | — | — | — | — | — | — | — | — | 1 |
| Screen target resolution | yes | yes | yes | yes | — | — | yes | yes | yes | — | — | — | — | 11 |
| Menu target resolution | yes | — | — | — | yes | — | yes | — | — | — | — | — | — | 5 |

The former fixed batch requested all 19 attributes for every snapshot. Static per-batch payload reduction is
therefore exact: standard Hint/Action 7 attributes (36.8%), experimental Hint/Action 5 (26.3%), Menu 8 (42.1%),
Scroll 5 (26.3%), Focus 18 (94.7%), Screen target resolution 8 (42.1%), and Menu target resolution 14 (73.7%). The
number of batch IPC calls is unchanged; this optimization reduces values requested and materialized within each call.
Real latency claims still require the workload protocol in [Accessibility scanning](accessibility-scanning.md).

The 2026-09-06 [visible traversal change](ax-visible-traversal.md) keeps this exact attribute matrix and batch
composition. It retains only the selected child list as node wrappers and preserves the full child count separately.
An explicit empty visible list now avoids descendant batches; unsupported visibility still falls back to all children.

## Ownership and verification

`AccessibilityScanner` owns purpose selection and resolves Focus from an explicit application PID.
`AXAttributePlan` owns the matrix. `SystemAccessibilityTransport`
owns batch execution and name-to-value decoding. Tests cross the transport seam to assert the exact ordered
attribute names selected for Hint, Action, Menu, Scroll, Focus, and both target-resolution paths. Existing scanner
tests continue to prove value-only snapshots, executor confinement, cancellation, deadline handling, and
latest-request-wins behavior.
