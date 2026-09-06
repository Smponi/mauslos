# Visible AX traversal

> read_when: changing AX child selection, scan work limits, batch decoding, or measuring scan latency

Since 2026-09-06, screen traversal distinguishes unavailable `AXVisibleChildren` from a successfully returned empty
array. An empty array ends traversal below that node. An unavailable, null, error, or non-array value falls back to
`AXChildren`. A non-empty array keeps its provider order. This follows Apple's
[visible-child contract](https://developer.apple.com/documentation/applicationservices/kaxvisiblechildrenattribute):
visible children are a subset of the full child list, including children currently scrolled into view.

The transport still requests both attributes in the same batch. It chooses the child array before creating retained
`SystemAXNode` wrappers. With a supported visible list, it creates wrappers only for that list; the unused full list
is released with the raw batch. `totalChildCount` preserves the full count for the existing Scroll group heuristic.
Menus request only `AXChildren`, so closed commands remain searchable. No per-node IPC roundtrip is added.

The optional collection in `AXNodeSnapshot` is intentional: `nil` means unavailable, `[]` means no visible children.
It receives a narrowly scoped SwiftLint exception to prevent those two states being collapsed again.
No live handles leave the scanner executor; snapshots remain local to one scan. Geometry, identity validation,
Latest-Wins guards, and the completed native Hint renderer retain their existing behavior.

## Evidence and scope

The minimal regression used one child with a visible frame under a container explicitly reporting no visible children.
Before the fix, the scanner returned that child and made two batches instead of one. The Release test failed both
assertions. After the fix, the same test passes. Large fixtures check bounded work for Hint, Action and Scroll;
additional tests cover unavailable attributes, overflow children under offscreen containers, full Scroll child counts,
closed menu discovery, and decoding of missing/null/error values.

A geometry-only offscreen fixture without `AXVisibleChildren` still visits all 5,001 nodes. This is intentional:
frameless and offscreen containers can have visible descendants. The optimization uses explicit provider visibility;
it does not infer subtree clipping from a parent's frame.

## Measurements

Apple M1 Pro, 16 GiB, macOS 26.6.2 (25G83), Xcode 26.6 (17F113). Release `-O`, testability enabled, coverage off,
serial XCTest. Baseline `9f0ed37` with the decoder extracted unchanged for measurement. Thirty samples after one
warm-up per case; upper-middle p50 and nearest-rank p95. Same fixture inputs and measurement code before/after.
[Raw samples, counts and reproduction metadata](reviews/2026-09-06-ax-visible-traversal-metrics.json).

Real scanner, synthetic transport, 5,000 offscreen child groups, zero results in each case:

| Visible list | Batches before → after | Requested attributes before → after | CPU p50 before → after | CPU p95 before → after |
|---|---:|---:|---:|---:|
| Present, empty | 5,001 → 1 | 60,012 → 12 | 8.123 → 0.009 ms | 9.487 → 0.033 ms |
| One child at index 4,999 | 2 → 2 | 24 → 24 | 0.011 → 0.010 ms | 0.024 → 0.019 ms |
| Unavailable | 5,001 → 5,001 | 60,012 → 60,012 | 8.272 → 7.747 ms | 8.697 → 8.352 ms |

These are scanner wall-clock intervals with **no AX IPC**. Unchanged-work timing differences are run variation,
not evidence of another optimization. The existing `axCalls` metric includes application-handle creation and the
window query: empty-list totals are 5,003 → 3 transport operations, not a measured count of IPC messages.

Production batch decoder, constructed attribute dictionaries containing 5,000 references to a locally created AX
application handle; no app content is read. Times include snapshot release, exclude IPC and raw batch-to-dictionary
conversion. Repeated handles measure wrapper construction/release, not 5,000 distinct remote elements:

| Visible list | Retained full-list wrappers before → after | CPU p50 before → after | CPU p95 before → after |
|---|---:|---:|---:|
| Present, empty | 5,000 → 0 | 0.257 → 0.002 ms | 0.281 → 0.002 ms |
| One child | 5,000 → 0 | 0.270 → 0.002 ms | 0.315 → 0.002 ms |
| Unavailable | 5,000 → 5,000 | 0.257 → 0.242 ms | 0.271 → 0.256 ms |

The one-child case additionally retains one visible wrapper both before and after. These counts are not RSS or
energy measurements. Both child attributes and all other profile attributes are still retrieved for every visited
node. Large provider-side child arrays, text values and redundant geometry remain potential costs.

No real Xcode/Obsidian latency is claimed; the earlier access limitation remains respected. No AX result cache,
streaming publication, menu truncation, depth-policy change or messaging timeout was introduced. Menu budgets/cycles,
web-wrapper depth, synchronous stalls and target-identity ambiguity remain open as described in the
[performance audit](reviews/2026-09-05-performance-audit.md). This change does not establish a 120-Hz interaction budget.

## Reproduce

```sh
TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 xcodebuild test \
  -scheme mouseless -configuration Release -enableCodeCoverage NO \
  -destination 'platform=macOS' -derivedDataPath /tmp/mouseless-ax-visible-build \
  -only-testing:mouselessTests/AccessibilityVisibleTraversalTests \
  -parallel-testing-enabled NO -resultBundlePath /tmp/mouseless-ax-visible-results.xcresult \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
```

Export `AX visible traversal` attachments with `xcrun xcresulttool export attachments`. Use a new result path per run.
The measurement test skips without the opt-in variable; the seven behavioral/decoder regressions run in the normal
gate. The sandbox can block Swift macros and xcresult's internal TestReport writes; use regular tool escalation.

Final gate: strict SwiftLint 0 violations in 118 files; SwiftFormat 0/119 files to change; Debug build succeeded;
197 tests executed, 189 passed, 8 opt-in tests skipped, 0 failures. The Release measurement method passed before and
after; the original minimal regression failed before and passed after. Local documentation links, every stored
percentile against its raw samples, and `git diff --check` passed. No timing thresholds were added to CI.
