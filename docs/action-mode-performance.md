# Action Mode Performance Architecture

> read_when: debugging Action Mode lag, modifying ActionSearchWorker/HintOverlay/ActionOverlay, adding ActionItem data

Action Mode renders a Spotlight-style overlay + on-screen hint labels simultaneously.
Every accepted query triggers fuzzy matching, result-list update, and hint-overlay update. The production scan is capped
at 300 candidates and the rendered result is capped at 100. Without careful architecture, matching, allocations, and a
full result sort can occupy the MainActor during input.

This document describes the performance-critical patterns and why they exist.

---

## Problem: 5 Bottlenecks That Multiplied

Before optimization, a single keystroke triggered:

```
Keystroke
  → ActionSearchWorker.search()
      → lowercased() on EVERY item title/desc/breadcrumb    ← O(n) × items
      → fuzzyScore() with String.distance() per char         ← O(n²) per item
  → ActionOverlayView rebuild
      → AttributedString offsetBy per matched char            ← O(n) × matches × rows
  → HintOverlayWindow.showHints()
      → new NSHostingView + new HintOverlayView               ← full SwiftUI tree rebuild
      → filter loop with lowercased() per hint element         ← O(n) × hints
```

Each issue is tolerable alone. Combined across the candidate set and repeated keystrokes, these costs can produce
visible input lag.

---

## Fix 1: HintOverlayWindow — State-Based Updates (CRITICAL)

**File:** `mouseless/HintMode/HintOverlayWindow.swift`

### Before
```swift
func showHints(...) {
    let hostingView = NSHostingView(rootView: HintOverlayView(...))  // NEW view tree
    contentView = hostingView  // REPLACES entire content
}
```
Called on every keystroke AND every arrow press. SwiftUI had to diff from scratch each time.

### After
```swift
@Observable
class HintOverlayState {
    var elements: [HintableElement] = []
    var typedChars = ""
    var selectedHint: String?
    // ...
}

func showHints(...) {
    if overlayState == nil {
        // First call: create view once
        overlayState = HintOverlayState()
        contentView = NSHostingView(rootView: HintOverlayView(state: overlayState!))
    }
    // Subsequent calls: mutate state → SwiftUI diffs automatically
    overlayState?.elements = elements
    overlayState?.typedChars = typed
    // ...
}
```

### Why it matters
- `NSHostingView` creation is expensive (bridging, layout setup)
- SwiftUI's diff engine is fast when updating existing views but slow when mounting new trees
- HintOverlayView can have 100+ child views (one per hint label)
- This single fix eliminates the largest source of lag

### Lifecycle
```
activate()  → creates HintOverlayWindow
showHints() → first call creates view+state; subsequent calls mutate state only
dismiss()   → nils overlayState, nils contentView, closes window
```
Both `HintModeDelegate` and `ActionModeController` use this same pattern.

---

## Fix 2: ActionSearchRanking — Array-Based Indexing (SEVERE)

**File:** `mouseless/ActionMode/ActionSearchRanking.swift`

### Before
```swift
private func fuzzyScore(query: String, target: String) -> (Int, [Int])? {
    // ...
    let currentIndex = target.distance(from: target.startIndex, to: targetIndex)  // O(n)!
    // called in loop = O(n²) total
}
```
Swift Strings use variable-width UTF-8. `String.distance(from:to:)` must walk from start → O(n) per call.

### After
```swift
private func fuzzyScore(query: [Character], target: [Character]) -> (Int, [Int])? {
    for ti in 0..<target.count {
        if query[qi] == target[ti] {        // O(1) array access
            matchedIndices.append(ti)        // ti IS the index
            // ...
        }
    }
}
```
Array indexing is O(1). The match loop becomes O(n) total.

---

## Fix 3: ActionOverlayView — Linear AttributedString Highlighting (HIGH)

**File:** `mouseless/ActionMode/ActionOverlayView.swift`

### Before
```swift
for index in match.matchedIndices {
    let stringIndex = desc.index(desc.startIndex, offsetBy: index)  // O(n) walk!
    // ...
}
```
For k matched chars in an n-length string: O(n×k). With 50 rows × 5 matches = thousands of O(n) walks.

### After
```swift
private static func highlightedAttributedString(...) -> AttributedString {
    let sortedIndices = indices.sorted()
    var stringIndex = text.startIndex
    var currentOffset = 0
    var indexPointer = 0

    while stringIndex < text.endIndex, indexPointer < sortedIndices.count {
        if currentOffset == sortedIndices[indexPointer] {
            // apply highlight
            indexPointer += 1
        }
        stringIndex = text.index(after: stringIndex)  // advance one at a time
        currentOffset += 1
    }
}
```
Single linear walk: O(n) total regardless of match count. Shared helper eliminates code duplication across `highlightedTitle` and `highlightedDescription`.

---

## Fix 4: ActionSearchWorker — Pre-Computed Lowercased Index (HIGH)

**File:** `mouseless/ActionMode/ActionSearchWorker.swift`

### Before
```swift
func match(query: String) -> [FuzzyMatch] {
    allItems.compactMap { item in
        fuzzyScore(query: queryLower, target: item.title.lowercased())        // per keystroke!
        fuzzyScore(query: queryLower, target: item.description.lowercased())  // per keystroke!
        fuzzyScore(query: queryLower, target: item.breadcrumbText.lowercased()) // per keystroke!
    }
}
```
`lowercased()` allocates a new String every call. For 200 items × 3 fields × every keystroke = 600 allocations.

### After
```swift
private struct CachedItem {
    let item: ActionItem
    let titleLower: [Character]       // pre-computed once
    let descLower: [Character]?       // pre-computed once
    let breadcrumbLower: [Character]? // pre-computed once
}

func setItems(_ items: [ActionItem]) {
    cachedItems = items.map { CachedItem(...) }  // computed once at scan time
}
```
`[Character]` arrays serve double duty: cached lowercase + O(1) indexing for fuzzyScore.

---

## Fix 5: ActionModeController — Cached Hint Codes (MEDIUM)

**File:** `mouseless/ActionMode/ActionModeController.swift`

### Before
```swift
hintsToShow = hintElements.filter { matchingHintCodes.contains($0.hint.lowercased()) }
```

### After
```swift
// Pre-computed when the value snapshot is committed (side-by-side cache)
hintLowerCodes = result.hintElements.map { $0.hint.lowercased() }

// Filter uses pre-computed codes
hintsToShow = zip(hintElements, hintLowerCodes).compactMap { element, lowerCode in
    matchingHintCodes.contains(lowerCode) ? element : nil
}
```

Additionally, `selectedHint?.lowercased()` is hoisted out of the `ForEach` in `HintOverlayView.body` — computed once per render instead of once per element.

---

## Data Flow (Current)

```
MainActor                                      ActionSearchWorker custom serial executor
    │                                                           │
    │ replace items + data generation ──────────────────────────▶│ normalize immutable index once
    │ stage query identity; cancel superseded task               │
    │ after 30 ms, start current query ─────────────────────────▶│ score all candidates
    │                                                           │ retain best 100 in bounded heap
    │                                                           │ materialize retained highlights
    │◀──────────────── result + data/query identity ─────────────│ stable final sort
    │ generation/current-task guard
    │ commit observable rows + hint state
    ▼
ActionOverlayView + persistent HintOverlayState
```

The coordinator is injected per controller; there is no global singleton. The worker is a clear owner, not a
`Task.detached` or global-queue escape hatch. Cancellation is cooperative for efficiency, while generation and task
identity at the MainActor commit gate provide correctness even when old work ignores cancellation and finishes later.

## Fix 6: CPU-01 — Confined Latest-Query-Wins Search (P2)

**Files:** `LatestActionSearchCoordinator.swift`, `ActionSearchWorker.swift`, `ActionSearchRanking.swift`

- MainActor work: copy the value snapshot, stage data/query identity, and commit a validated result.
- Worker work: normalization, fuzzy scoring, partial selection, highlight-index materialization, and final sort.
- Stable ordering: score descending, then original candidate position; empty query remains menu-first and stable.
- Reentrancy: every request carries data and query generations. A newer query cancels the previous task immediately,
  before debounce. Only the current task with both current generations can commit.
- Work bound at the production cap: all 300 candidates may be evaluated, but at most 100 matches receive highlight
  arrays and enter the final sort. Previously, every match was materialized and the complete match set was sorted.

`ActionSearchInstrumentation` emits one interval with counts per query. It records candidate/evaluated/matched/retained/
materialized counts and ranking comparisons, but never query text, item content, target identity, or per-candidate
events. Tests inject deterministic workers and controlled continuations; no timing sleeps are required.

### Why not Metal

The bounded workload is at most 300 short, variable-length Unicode values with data-dependent branches and stable
CPU-side ordering. Encoding buffers, dispatching a GPU kernel, transferring results back, and reconstructing highlight
indices would add fixed work larger than this small batch while complicating cancellation and determinism. CPU
confinement plus pre-normalization and top-k removes the MainActor contention without GPU setup/transfer cost. Revisit
only if Instruments shows materially larger candidate sets or sustained matching throughput, not from API fashion.

---

## Existing Safeguards

These were already in place before the optimization:

| Mechanism | Location | Purpose |
|-----------|----------|---------|
| 30ms debounce | `ActionModeController.updateQuery()` | Prevents matching on every keystroke during fast typing |
| Immediate query staging | `LatestActionSearchCoordinator` | Invalidates older work before the debounce expires |
| 100-item top-k | `ActionSearchRanking` | Bounds materialization and final sorting, not only rendering |
| Cache check | `updateHintHighlight()` | Skips HintOverlay update when query+selection unchanged |
| Common scoped scanner | `AccessibilityScanner` + `ActionScanner` mapper | One PID-bound value snapshot for menu and hint targets |

---

## Rules for Future Changes

1. **Never create new NSHostingView per update.** Mutate `@Observable` state.
2. **Never use `String.distance(from:to:)` or `string.index(_:offsetBy:)` in loops.** Convert to `[Character]` first.
3. **Cache `lowercased()`** at index-preparation time, not per-query.
4. **Preserve data/query identity and the MainActor commit gate.** Cancellation alone is not a correctness guarantee.
5. **Keep the top-k bound and stable source-order tie-break.** Do not restore a full match-set sort.
6. **Profile with Instruments** (Time Profiler + signposts) before changing the debounce or executor boundary.
