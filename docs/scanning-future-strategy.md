# Scanning Performance: Future Strategy

> read_when: Xcode/native-app scanning still too slow, exploring alternatives to AX tree walking, evaluating UIKit/AppKit/CoreAnimation for overlays

## Current State (Post Phase 5-7)

| App Type | Uncached Latency | Bottleneck |
|----------|-----------------|------------|
| Finder, Settings | <200ms | None (few elements) |
| Safari, Terminal | <300ms | Medium AX tree |
| VS Code, Obsidian | <400ms | Deep Electron nesting (mitigated by WebArea fast path) |
| **Xcode** | **500-1000ms** | **Wide + deep native AX tree, many IPC calls** |

Xcode is the stress test. Its AX tree has ~5000+ nodes across editors, navigators, inspectors, debug area, toolbar, and tab bar. Even with batch IPC and scan bounds, we visit 500-1000 nodes with 1-2 IPC calls each.

---

## Would UIKit / AppKit Help?

**Short answer: No.** The bottleneck is AX tree scanning (IPC), not UI rendering.

### Overlay Rendering (Not the Bottleneck)

The hint overlay uses SwiftUI via `NSHostingView`. After the Phase 1 fix (state-based updates, no view tree rebuild), rendering 300 hint labels takes <20ms. Alternatives:

| Approach | Potential Gain | Effort | Verdict |
|----------|---------------|--------|---------|
| SwiftUI (current) | Baseline | -- | Good enough. State-based diffs are fast. |
| AppKit `NSView.draw()` | ~5-10ms | Medium | Marginal gain. Only worth it for 1000+ labels. |
| Core Animation (`CATextLayer`) | ~10-15ms | High | Fastest possible. Skip SwiftUI entirely, position CALayers directly. No diff overhead. |
| Metal / Core Graphics | ~15ms | Very high | Overkill. We're drawing text labels, not a game. |

**Verdict:** Overlay rendering is solved. Don't touch it unless profiling shows >50ms in rendering.

### AX Scanning (The Actual Bottleneck)

UIKit/AppKit have zero relevance here. The Accessibility API is the only macOS API for discovering UI elements in other processes. There is no alternative API.

---

## Potential Future Optimizations

### Tier 1: High Impact, Feasible

#### 1. App-Specific Scan Profiles

Different apps need different scan strategies. Instead of one-size-fits-all depth/bounds:

```swift
struct ScanProfile {
    let maxDepth: Int
    let maxElements: Int
    let maxChildrenPerNode: Int
    let skipRoles: Set<String>    // app-specific roles to skip
    let priorityRoles: Set<String> // scan these subtrees first
}

// Xcode: shallow, skip source editor internals, prioritize toolbar/navigator
// VS Code: deep web area, skip wrapper layers
// Finder: simple, default settings
```

**Impact:** Xcode could skip the entire source editor subtree (AXTextArea already skipped, but surrounding AXScrollArea/AXSplitGroup still visited). Could reduce visited nodes by ~30-50%.

**Effort:** Medium. Need per-app configuration + UI for custom profiles.

#### 2. Viewport-Aware Scanning — IMPLEMENTED (Phase 8)

`clipRect` parameter propagated through `scanRecursively`. At each scroll container (AXScrollArea, AXList, AXOutline, AXTable), the clip rect narrows to the container's visible frame. Children outside are rejected after frame extraction — no clickability check, no description fetch, no recursion.

For Xcode's file navigator (500+ rows, ~30 visible): ~94% reduction in navigator IPC calls.

See `docs/OPTIMIZATION_PLAN.md` Phase 8 for details.

#### 3. Incremental Cache Updates

Currently any structural change → full rescan. Instead, track which subtree changed and only rescan that branch:

```swift
// AXObserver callback includes the changed element
func handleUIChange(element: AXUIElement, notification: String) {
    let changedSubtree = identifySubtree(element)
    partialRescan(subtree: changedSubtree)
}
```

**Impact:** Menu open/close only rescans the menu, not the entire window. Window resize only rescans affected panels.

**Effort:** High. Requires tree diffing, subtree identification, and careful cache merging. Risk of stale cache entries.

#### 4. Breadth-First with Priority Queue

Current scan is depth-first. Buttons/links near the top of the tree are found quickly, but we keep scanning deeper before returning. A priority-based approach:

```swift
// Scan toolbar/menu first (depth 0-3), then content (depth 3-8), then deep nesting
// Return early partial results for instant display, continue scanning in background
```

Combined with **progressive hint display**: show hints as they're found, not after full scan completes. User can start typing before scan finishes.

**Impact:** Perceived latency drops to <100ms even for Xcode (toolbar hints appear instantly). Full scan continues in background.

**Effort:** Medium-High. Requires streaming results to the overlay, hint reassignment as new elements arrive.

### Tier 2: Moderate Impact, Exploratory

#### 5. Hit-Test Grid Sampling

Instead of walking the AX tree, sample the screen at regular intervals using `AXUIElementCopyElementAtPosition`:

```swift
// Sample every 20px across the visible area
for x in stride(from: 0, to: screenWidth, by: 20) {
    for y in stride(from: 0, to: screenHeight, by: 20) {
        AXUIElementCopyElementAtPosition(app, x, y, &element)
        // Collect unique elements
    }
}
```

**Pros:** O(screen_area / grid_size²) calls regardless of tree complexity. For 1920×1080 at 20px grid = ~5000 calls. But each call is 1 IPC.

**Cons:** Misses small elements between grid points. Misses overlapped elements. Same IPC cost as tree walk for dense UIs. Not suitable as primary strategy.

**Use case:** Hybrid approach — grid sampling for quick initial results + targeted tree walk for missed areas.

#### 6. Process-Side AX Helper (Injection)

macOS allows code injection via `DYLD_INSERT_LIBRARIES` or accessibility bundles. A helper dylib loaded into the target process could query the AX tree **locally** (no IPC):

```swift
// Inside target process:
let elements = NSAccessibility.accessibilityElements() // local call, no IPC
// Send result back via XPC/Mach port
```

**Pros:** Eliminates IPC entirely. Local AX queries are ~100x faster.

**Cons:** Requires SIP workaround or entitlement. Privacy/security concerns. App-specific compatibility issues. Not viable for App Store distribution. Fragile across macOS versions.

**Verdict:** Research only. Not production-viable without significant compromise.

#### 7. Window Server Compositor Information

`CGWindowListCopyWindowInfo` provides window-level metadata without AX queries. Combined with `CGWindowListCreateImage` for visual analysis:

```swift
let windowInfo = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
// Get window bounds, layer, owner — but NOT internal UI elements
```

**Limitation:** Only provides window-level granularity. Cannot discover buttons, links, or other interactive elements within windows. Would need computer vision / OCR to find clickable regions — unreliable and slow.

**Verdict:** Not applicable for element-level scanning.

---

## Recommended Next Steps

1. **Measure first.** Add timing instrumentation to `scanClickableElements`:
   ```swift
   let start = CFAbsoluteTimeGetCurrent()
   // ... scan ...
   let elapsed = CFAbsoluteTimeGetCurrent() - start
   logInfo(.hintMode, "Scan: \(Int(elapsed * 1000))ms, \(results.count) elements, \(nodesVisited) nodes")
   ```
   This tells us exactly where time goes per app.

2. ~~**Viewport-aware scanning**~~ — **DONE** (Phase 8). clipRect narrows at scroll containers.

3. **Progressive hint display** (Tier 1, #4) — best perceived-latency improvement. Show what we have immediately, refine in background.

4. **App profiles** (Tier 1, #1) — quick win for known heavy apps. Could ship as a built-in config.

---

## What Will NOT Help

| Approach | Why Not |
|----------|---------|
| More parallelism (per-subtree tasks) | AX calls serialize on the target process main thread. More threads = more contention, not more throughput. |
| Caching AXUIElement refs across scans | Elements become stale. AXUIElement is a Mach port proxy — the target process can invalidate it anytime. |
| Using `NSAccessibility` protocol instead of `AXUIElement` C API | Same IPC underneath. `NSAccessibility` is a convenience wrapper, not a different transport. |
| Replacing SwiftUI overlay with AppKit | Rendering is <20ms. Not the bottleneck. |
| GPU-accelerated scanning | AX is CPU-bound IPC. GPU cannot help with Mach messages. |
