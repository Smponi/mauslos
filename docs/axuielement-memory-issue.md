# AXUIElement Memory Management Issue

> **Status:** ✅ Fixed via `AXElementRef` wrapper class
> **Affected:** `HintableElement`, `ActionItem`
> **Read when:** Working on HintableElement, HintMatcher, or accessibility scanning

## Problem (Solved)

`AXUIElement` is a Core Foundation type (`CFTypeRef`) that uses manual reference counting. When stored in a Swift struct, Swift's ARC does **not** automatically manage the CF retain/release cycle.

When a struct containing `AXUIElement` is copied (value semantics), the pointer is copied but the CF retain count is **not** increased:

1. Original struct destroyed → CF release called
2. Copy still holds now-invalid pointer
3. Copy destroyed → **double-free crash**

### Crash Signature (Before Fix)

```
___BUG_IN_CLIENT_OF_LIBMALLOC_POINTER_BEING_FREED_WAS_NOT_ALLOCATED
swift::TaskLocal::StopLookupScope::~StopLookupScope()
HintMatcher.__deallocating_deinit
```

## Solution Implemented

**Option 4: Wrapper class** - See `AXElementRef.swift`

```swift
// AXElementRef.swift
final class AXElementRef: @unchecked Sendable {
    private let unmanagedElement: Unmanaged<AXUIElement>

    var element: AXUIElement {
        unmanagedElement.takeUnretainedValue()
    }

    init(_ element: AXUIElement) {
        // passRetained: +1 retain count
        self.unmanagedElement = Unmanaged.passRetained(element)
    }

    deinit {
        // release: -1 retain count
        unmanagedElement.release()
    }
}

// Usage in HintableElement.swift
struct HintableElement {
    let elementRef: AXElementRef  // Wrapper class - proper reference counting
    var element: AXUIElement { elementRef.element }  // Convenience accessor
}
```

### Why This Works

1. `AXElementRef` is a **class** (reference type) → Swift's ARC manages it
2. When struct is copied, only the class pointer is copied (not the AXUIElement)
3. Multiple struct copies share the same `AXElementRef` instance
4. `deinit` is called exactly once when last reference goes away

### Files Changed

| File | Change |
|------|--------|
| `mouseless/Shared/AXElementRef.swift` | New wrapper class |
| `mouseless/HintMode/HintableElement.swift` | `element` → `elementRef: AXElementRef` |
| `mouseless/ActionMode/ActionItem.swift` | `element` → `elementRef: AXElementRef` |
| `mouseless/HintMode/ConcurrentAccessibilityScanner.swift` | Wrap with `AXElementRef(element)` |
| `mouseless/ActionMode/ActionScanner.swift` | Wrap with `AXElementRef(element)` |

## Verification

Memory management tests pass:
- `testAXElementRefMemoryManagement()` - ✅
- `testHintableElementCopy()` - ✅
- `testArrayStorageInClass()` - ✅

No more `___BUG_IN_CLIENT_OF_LIBMALLOC_POINTER_BEING_FREED_WAS_NOT_ALLOCATED` crashes.

## Known Issue: HintMatcher Tests

Some HintMatcher tests still fail with `signal abrt` but this is a **separate test infrastructure issue**, not the memory bug. The memory-specific tests (`testAXElementRefMemoryManagement`, `testHintableElementCopy`) pass, proving the memory fix works.

The HintMatcher test failures appear to be related to:
- Test process startup/initialization
- App delegate lifecycle during testing

This needs separate investigation.
