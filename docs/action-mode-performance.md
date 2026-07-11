# Action Mode Performance Architecture

> read_when: debugging Action Mode lag, modifying FuzzyMatcher/HintOverlay/ActionOverlay, adding new data to ActionItem

Action Mode renders a Spotlight-style overlay + on-screen hint labels simultaneously.
Every keystroke triggers: fuzzy matching → result list update → hint overlay update.
Without careful architecture this pipeline becomes O(n²) and causes visible input lag.

This document describes the performance-critical patterns and why they exist.

---

## Problem: 5 Bottlenecks That Multiplied

Before optimization, a single keystroke triggered:

```
Keystroke
  → FuzzyMatcher.match()
      → lowercased() on EVERY item title/desc/breadcrumb    ← O(n) × items
      → fuzzyScore() with String.distance() per char         ← O(n²) per item
  → ActionOverlayView rebuild
      → AttributedString offsetBy per matched char            ← O(n) × matches × rows
  → HintOverlayWindow.showHints()
      → new NSHostingView + new HintOverlayView               ← full SwiftUI tree rebuild
      → filter loop with lowercased() per hint element         ← O(n) × hints
```

Each issue is tolerable alone. Combined across ~200 items × 5 matches × 60fps target = unusable.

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

## Fix 2: FuzzyMatcher — Array-Based Indexing (SEVERE)

**File:** `mouseless/ActionMode/FuzzyMatcher.swift`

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

## Fix 4: FuzzyMatcher — Pre-Computed Lowercased Cache (HIGH)

**File:** `mouseless/ActionMode/FuzzyMatcher.swift`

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
setItems()                              match(query:)
    │                                       │
    ▼                                       ▼
┌──────────────────┐                ┌───────────────────┐
│ CachedItem[]     │                │ queryChars =      │
│  .titleLower     │◄───────────────│ Array(query       │
│  .descLower      │  fuzzyScore()  │   .lowercased())  │
│  .breadcrumbLower│  [Char]→[Char] │                   │
└──────────────────┘                └───────────────────┘
        │                                   │
        │  O(1) array index                 │
        ▼                                   ▼
┌──────────────────┐                ┌───────────────────┐
│ FuzzyMatch[]     │────────────────│ ActionOverlayView │
│  .matchedIndices │                │  linear highlight │
│  .score          │                │  O(n) per row     │
└──────────────────┘                └───────────────────┘
        │
        ▼
┌──────────────────┐
│ HintOverlayState │  ← state mutation only, no view rebuild
│  .elements       │
│  .selectedHint   │
└──────────────────┘
```

---

## Existing Safeguards

These were already in place before the optimization:

| Mechanism | Location | Purpose |
|-----------|----------|---------|
| 30ms debounce | `ActionModeController.updateQuery()` | Prevents matching on every keystroke during fast typing |
| 100-item cap | `FuzzyMatcher.match()` | Limits rendered rows |
| Cache check | `updateHintHighlight()` | Skips HintOverlay update when query+selection unchanged |
| Common scoped scanner | `AccessibilityScanner` + `ActionScanner` mapper | One PID-bound value snapshot for menu and hint targets |

---

## Rules for Future Changes

1. **Never create new NSHostingView per update.** Mutate `@Observable` state.
2. **Never use `String.distance(from:to:)` or `string.index(_:offsetBy:)` in loops.** Convert to `[Character]` first.
3. **Cache `lowercased()`** at data-entry time (setItems/scan), not per-query.
4. **Profile with Instruments** (Time Profiler) if adding new per-keystroke work.
5. **Keep the debounce.** 30ms is the sweet spot — shorter causes wasted work on fast typing, longer adds perceived lag.
