# Hint Mode Performance Optimization Plan

> read_when: debugging scan latency, Xcode/native-app lag, adding new AX attributes, modifying UIChangeWatcher or ConcurrentAccessibilityScanner
>
> Goal: Instant hint/action mode trigger (<16ms cached, <200ms miss for native, <400ms miss for Electron), minimal memory

## Implementation Status

| Phase | Status | Impact |
|-------|--------|--------|
| Phase 1: Electron Fast Path | Done | ~50ms saved for known Electron apps |
| Phase 2: Smart Cache Invalidation | Done (revised) | Structural-only notifications, 500ms debounce, toggle |
| Phase 3: Memory Optimization | Done | `CachedHintEntry` lightweight type |
| Phase 4: Concurrency | Skipped | Already per-window parallel |
| Phase 5: Batch IPC | Done | ~5x fewer Mach IPC roundtrips per node |
| Phase 6: Native App Scan Bounds | Done | maxElements, maxChildren, AXTextArea skip, honest depth |
| Phase 7: Hot-Loop Allocation | Done | All constant Sets hoisted to instance properties |
| Phase 8: Viewport-Aware Scanning | Done | Skips scrolled-out-of-view subtrees entirely |
| Phase 9: Accessibility Labels | Done | All settings controls labeled for Action Mode |

---

## Architecture: Why AX Scanning Is Expensive

The macOS Accessibility API (`AXUIElement`) is IPC-based. Every `AXUIElementCopyAttributeValue` call is a **synchronous Mach message** to the target process and back (~0.3-1ms each). The target process must serialize the response on its main thread.

For an app like Xcode:
- AX tree: ~5000+ nodes (editors, navigators, toolbars, debug areas)
- Pre-optimization: 6+ sequential IPC calls per node = 30,000+ roundtrips = **~10-15s**
- Post-optimization: 1 batch IPC + bounded nodes = ~500-1000 roundtrips = **<1s**

There is no way to avoid IPC entirely while using the Accessibility API. The only levers are:
1. **Fewer nodes visited** (early termination, depth/children caps, role skipping)
2. **Fewer IPC calls per node** (batch API, role-first rejection)
3. **Avoid unnecessary rescans** (smart cache invalidation)

---

## Phase 1: Electron Fast Path

**File:** `HintMode/KnownElectronApps.swift`

Known Electron apps get a 5-level fast search for WebArea instead of 15-level default.
Falls back to full search if WebArea not found quickly.

```swift
KnownElectronApps.bundleIDs = [
    "com.microsoft.VSCode",
    "md.obsidian",
    "com.tinyspeck.slackmacgap",
    "com.hnc.Discord",
    ...
]
```

---

## Phase 2: Smart Cache Invalidation (Revised)

**File:** `HintMode/UIChangeWatcher.swift`

Uses `AXObserverCreate()` + `AXObserverAddNotification()` to watch for **structural-only** notifications:

```
kAXUIElementDestroyedNotification      -- element removed
kAXWindowMovedNotification             -- window geometry
kAXWindowResizedNotification           -- window geometry
kAXMenuOpenedNotification              -- menu state
kAXMenuClosedNotification              -- menu state
kAXFocusedUIElementChangedNotification -- focus navigation
```

**Removed** (caused false-positive thrashing):
- ~~`kAXValueChangedNotification`~~ -- fires on every cursor blink, keystroke
- ~~`kAXSelectedChildrenChangedNotification`~~ -- fires on selection changes in editors

**Debounce:** 500ms (was 50ms). Collapses rapid focus changes (tab switching, dialog open/close) into a single rescan. Cursor blink at ~500ms interval no longer causes constant invalidation.

**Toggle:** `UserSettings.uiChangeWatcherEnabled` (Settings > Hint Mode > "Smart Cache Invalidation"). When off, cache relies on 30s TTL only. For users where AXObserver still causes CPU issues.

**File:** `HintMode/HintCacheManager.swift` -- guards both `uiWatcher.watch()` calls on the setting.

---

## Phase 3: Memory Optimization

**File:** `HintMode/HintableElement.swift`

`CachedHintEntry` struct -- lightweight version without `AXUIElement` ref:

```swift
struct CachedHintEntry: Identifiable {
    let frame: CGRect
    let hint: String
    let description: String?
    let role: String
}
```

`resolveElement(at: CachedHintEntry)` in `ConcurrentAccessibilityScanner` for on-demand resolution.

---

## Phase 5: Batch IPC (Major Performance Win)

**File:** `HintMode/ConcurrentAccessibilityScanner.swift`

### Problem

Each `AXUIElementCopyAttributeValue` = 1 Mach IPC roundtrip. The scanner needed 6+ per node:

```
getFrame()    → 2 calls (AXPosition + AXSize) or 3 (+ AXFrame attempt)
hidden check  → 1 call  (AXHidden)
role/subrole  → 2 calls (AXRole + AXSubrole)
children      → 1 call  (AXChildren)
─────────────────────────
Total: 6+ IPC per node × 1000+ nodes = seconds of latency
```

### Fix

`AXUIElementCopyMultipleAttributeValues` batches all 6 attributes into **1 IPC call**:

```swift
AXUIElementCopyMultipleAttributeValues(
    element,
    [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute,
     kAXSizeAttribute, "AXHidden", kAXChildrenAttribute] as CFArray,
    AXCopyMultipleAttributeOptions(rawValue: 0),
    &rawValues
)
```

Returns a CFArray where each entry is either the value or an error marker for missing attributes. Values extracted via type checking (`CFGetTypeID` for AXValue, `as?` for String/Bool/Array).

### Role-First Rejection

Role is checked **before** frame extraction. Nodes with ignored roles (AXScrollBar, AXSplitter, etc.) are rejected with 0 additional processing -- the role is already in the batch result.

### Screen Frame Caching

`NSScreen.main?.frame` captured once per scan via `MainActor.run` and passed as parameter. Previously accessed per-element from background threads (also a thread-safety bug).

---

## Phase 6: Native App Scan Bounds

**File:** `HintMode/ConcurrentAccessibilityScanner.swift`

Native apps like Xcode have wide, deep AX trees. Without bounds, the scanner visits thousands of non-clickable nodes.

### Bounds Applied

| Bound | Value | Rationale |
|-------|-------|-----------|
| `maxElements` | 300 | Global cap. More hints than 300 are unusable (2-3 char labels). Triggers early termination. |
| `maxChildrenPerNode` | 50 | Caps tables/outlines. Xcode file navigator can have 500+ rows; off-screen rows are wasted work. |
| `AXTextArea` in stopRecursionRoles | -- | Code editors have thousands of AXStaticText children (one per line). The AXTextArea itself is clickable but children are not useful click targets. |
| `isWebContent` flag | -- | Container-depth-skip (AXGroup/AXGenericElement don't count as depth) now only applies inside Electron WebAreas. Native apps count every level honestly. |

### Why Container-Depth-Skip Was Wrong for Native Apps

Electron apps wrap everything in artificial AXGroup/AXGenericElement layers (~10 deep). Skipping these for depth counting lets depth=15 reach the actual content.

Native apps (Xcode, Finder) use AXGroup for real structural grouping. Without counting them, effective depth was unbounded -- depth=15 could walk 50+ real levels deep, scanning thousands of irrelevant nodes.

---

## Phase 7: Hot-Loop Allocation Cleanup

**File:** `HintMode/ConcurrentAccessibilityScanner.swift`

Six `Set<String>` constants were allocated as local variables inside `scanRecursively` and `isElementClickable` -- recreated on every recursive call (thousands of times per scan):

```swift
// BEFORE (inside function body, per-call allocation):
let ignoreRoles: Set<String> = ["AXScrollBar", ...]
let alwaysClickableRoles: Set<String> = ["AXButton", ...]

// AFTER (instance property, allocated once):
private let ignoreRoles: Set<String> = [...]
private let alwaysClickableRoles: Set<String> = [...]
```

Hoisted: `ignoreRoles`, `alwaysClickableRoles`, `clickableActions`, `webContentRoles`, `textRoles`, `stopRecursionRoles`.

---

## Phase 8: Viewport-Aware Scanning

**File:** `HintMode/ConcurrentAccessibilityScanner.swift`

### Problem

Scroll containers (AXScrollArea, AXList, AXOutline, AXTable) can have hundreds of children. Only ~30 are visible in the viewport. The scanner visited ALL children, fetched their frames via batch IPC, then rejected off-screen ones. For Xcode's file navigator with 500+ rows, that's ~470 wasted batch calls.

### Fix

`clipRect` parameter propagated through recursion. Narrows at each scroll container:

```swift
// When entering a scroll container, narrow the visible rect
if scrollContainerRoles.contains(role) {
    childClipRect = visibleRect.intersection(frame)
}
```

Children whose frame doesn't intersect the `clipRect` are rejected immediately after frame extraction — no further processing (clickability, description, children recursion).

**Key insight:** AXScrollArea's `frame` = the visible viewport rectangle. Children that are scrolled out of view have positions outside this rect. By intersecting the clip rect with the scroll area frame, we get the precise visible region.

**Cascading effect:** Nested scroll areas (e.g., Xcode: window → split view → navigator scroll area → outline) each narrow the clip rect further.

### Impact

For Xcode with file navigator open:
- Before: ~500 rows visited × 1 batch IPC = ~500 calls for navigator alone
- After: ~30 visible rows × 1 batch IPC = ~30 calls
- **~94% reduction** in navigator-related IPC calls

---

## Phase 9: Accessibility Labels for Own UI

**Files:** `UI/SettingsView.swift`, `UI/VIMModeSettingsView.swift`

### Problem

In macOS SwiftUI Forms, controls (Toggle, Slider, Stepper) get separated from their labels in the AX tree. The checkbox/slider becomes a standalone AXCheckBox/AXSlider without description → Action Mode shows "UI Element" instead of the setting name.

### Fix

Added `.accessibilityLabel()` to all form controls:

```swift
Toggle("Hint Mode", isOn: $settings.hintModeEnabled)
    .accessibilityLabel("Hint Mode")

Stepper("", value: $settings.hintScanningDepth, in: 5...50)
    .accessibilityLabel("Scan Depth")

Slider(value: $settings.hintLabelScale, in: 0.6...1.2, step: 0.05)
    .accessibilityLabel("Hint Label Size")
```

**Controls labeled:** All Toggles (14), Sliders (4), Steppers (1) across GeneralSettingsView, ScrollSettingsView, and VIMModeSettingsView.

---

## Files Modified/Created

| File | Changes |
|------|---------|
| `HintMode/KnownElectronApps.swift` | Bundle ID set for Electron fast path |
| `HintMode/UIChangeWatcher.swift` | AXObserver wrapper; structural-only notifications; 500ms debounce |
| `HintMode/HintCacheManager.swift` | UIChangeWatcher integration, toggle guard, TTL 30s |
| `HintMode/ConcurrentAccessibilityScanner.swift` | Batch IPC, role-first rejection, scan bounds, instance properties, screenFrame caching, viewport-aware clipRect |
| `HintMode/HintableElement.swift` | `CachedHintEntry` struct |
| `Core/MouseAction.swift` | `uiChangeWatcherEnabled` setting |
| `UI/SettingsView.swift` | Smart Cache Invalidation toggle, Action Mode key recorder, accessibility labels |
| `UI/VIMModeSettingsView.swift` | Accessibility labels for VIM settings controls |

---

## Verification

### Manual Test Apps
- **Xcode** (native, complex) -- the stress test. Should activate in <1s uncached.
- **VS Code** (Electron, known list) -- tests WebArea fast path + container-depth-skip
- **Obsidian** (Electron, heuristics) -- tests experimental heuristics path
- **Finder** (native, simple) -- baseline
- **Safari** (native, medium) -- web content without Electron wrappers

### Target Metrics
- Cache hit rate: >80%
- Hint latency (cached): <16ms
- Hint latency (miss, native simple): <200ms
- Hint latency (miss, native complex/Xcode): <800ms
- Hint latency (miss, Electron): <400ms
- Memory per app: <1MB

---

## Rollback

Each phase is independent:
1. Remove `KnownElectronApps.swift`, revert `scanTree()` fast path
2. Remove `UIChangeWatcher.swift`, revert HintCacheManager TTL to 3s
3. Revert to `[HintableElement]` only, remove `CachedHintEntry`
4. Revert `scanRecursively` to individual `AXUIElementCopyAttributeValue` calls
5. Remove scan bounds (maxElements, maxChildrenPerNode), remove AXTextArea from stopRecursionRoles
6. Move Sets back to local variables (no functional change, just allocation overhead)
7. Remove `clipRect` parameter from `scanRecursively`, revert to screenFrame-only visibility check
8. Remove `.accessibilityLabel()` modifiers from settings views (cosmetic only, no functional impact)
