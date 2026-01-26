# Hint Mode Performance Optimization Plan

> Goal: Instant hint/action mode trigger (<16ms cached, <100ms miss), minimal memory

## Implementation Status

| Phase | Status | Impact |
|-------|--------|--------|
| Phase 1: Electron Fast Path | ✅ Done | ~50ms saved for known Electron apps |
| Phase 2: Smart Cache Invalidation | ✅ Done | 30s TTL + AXObserver invalidation |
| Phase 3: Memory Optimization | ✅ Done | `CachedHintEntry` lightweight type |
| Phase 4: Concurrency | Skipped | Already per-window parallel |

---

## Implemented Changes

### Phase 1: Electron Fast Path

**File:** `mouseless/HintMode/KnownElectronApps.swift` (new)

Known Electron apps get a 5-level fast search for WebArea instead of 15-level default.
Falls back to full search if WebArea not found quickly.

```swift
KnownElectronApps.bundleIDs = [
    "com.microsoft.VSCode",
    "md.obsidian",
    "com.tinyspeck.slackmacgap",  // Slack
    "com.hnc.Discord",
    "notion.id",
    "com.figma.Desktop",
    "com.spotify.client",
    ...
]
```

### Phase 2: Smart Cache Invalidation

**File:** `mouseless/HintMode/UIChangeWatcher.swift` (new)

Uses `AXObserverCreate()` + `AXObserverAddNotification()` to watch for:
- `kAXFocusedUIElementChangedNotification`
- `kAXValueChangedNotification`
- `kAXUIElementDestroyedNotification`
- `kAXWindowMovedNotification`, `kAXWindowResizedNotification`
- `kAXMenuOpenedNotification`, `kAXMenuClosedNotification`
- `kAXSelectedChildrenChangedNotification`

**Behavior:**
- 50ms debounce to prevent thrashing during rapid UI changes (scrolling)
- Invalidates cache and triggers rescan on UI change
- TTL extended from 3s → 30s (AXObserver handles invalidation)

### Phase 3: Memory Optimization

**File:** `mouseless/HintMode/HintableElement.swift` (modified)

Added `CachedHintEntry` struct - lightweight version without `AXUIElement` ref:

```swift
struct CachedHintEntry: Identifiable {
    let frame: CGRect
    let hint: String
    let description: String?
    let role: String  // For verification during resolution
}
```

**File:** `mouseless/HintMode/ConcurrentAccessibilityScanner.swift` (modified)

Added `resolveElement(at: CachedHintEntry)` for on-demand element resolution.

---

## Files Modified/Created

| File | Changes |
|------|---------|
| `HintMode/KnownElectronApps.swift` | **NEW** - bundle ID set |
| `HintMode/UIChangeWatcher.swift` | **NEW** - AXObserver wrapper |
| `HintMode/ConcurrentAccessibilityScanner.swift` | Fast path + element resolution |
| `HintMode/HintCacheManager.swift` | UIChangeWatcher integration, TTL 30s, lightweight cache |
| `HintMode/HintableElement.swift` | Add `CachedHintEntry` struct |

---

## Verification

### Manual Test Apps
- VS Code (Electron, known list)
- Obsidian (Electron, known list)
- Slack (Electron, known list)
- Safari (native, not Electron)
- Xcode (native, complex)
- Finder (native, simple)

### Target Metrics
- Cache hit rate: >80%
- Hint latency (cached): <16ms
- Hint latency (miss): <100ms
- Memory per app: <1MB

---

## Rollback

Each phase is independent:
1. Remove `KnownElectronApps.swift`, revert `scanTree()` fast path
2. Remove `UIChangeWatcher.swift`, revert HintCacheManager TTL to 3s
3. Revert to `[HintableElement]` only, remove `CachedHintEntry`
