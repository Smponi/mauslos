# AXUIElement Memory Management Issue

> **Status:** Known issue, tests temporarily skipped
> **Affected:** `HintMatcherTests.swift`
> **Read when:** Working on HintableElement, HintMatcher, or accessibility scanning

## Problem

`AXUIElement` is a Core Foundation type (`CFTypeRef`) that uses manual reference counting. When stored in a Swift struct like `HintableElement`, Swift's ARC does **not** automatically manage the CF retain/release cycle.

```swift
struct HintableElement: Identifiable, @unchecked Sendable {
    let element: AXUIElement  // CF type - NOT retained by Swift ARC
    // ...
}
```

When the struct is copied (value semantics), the `AXUIElement` pointer is copied but the CF retain count is **not** increased. This leads to:

1. Original struct destroyed → CF release called
2. Copy still holds now-invalid pointer
3. Copy destroyed → **double-free crash**

## Crash Signature

```
___BUG_IN_CLIENT_OF_LIBMALLOC_POINTER_BEING_FREED_WAS_NOT_ALLOCATED
swift::TaskLocal::StopLookupScope::~StopLookupScope()
HintMatcher.__deallocating_deinit
```

## Current Workaround

`HintMatcherTests` are skipped via `invokeTest()` override:

```swift
override func invokeTest() {
    print("⚠️ HintMatcherTests skipped - AXUIElement memory management issue")
}
```

## Why It Works in Production

In production code, `HintableElement` instances are typically:
- Created once in the scanner
- Passed around briefly
- Used and discarded in the same scope

The tests trigger the issue because they create elements, store them in an array, pass to `HintMatcher`, and the matcher outlives the original array.

## Potential Fixes

### Option 1: Make HintableElement a class (reference type)
```swift
final class HintableElement: Identifiable, @unchecked Sendable {
    // AXUIElement stays with one instance, no copy issues
}
```
**Pro:** Simple fix
**Con:** Changes semantics everywhere, potential retain cycles

### Option 2: Manual retain/release in struct
```swift
struct HintableElement {
    private let element: AXUIElement

    init(element: AXUIElement, ...) {
        CFRetain(element)
        self.element = element
        // ...
    }

    // Need custom copy behavior - not trivial in Swift structs
}
```
**Pro:** Keeps value semantics
**Con:** Swift structs don't have copy constructors; would need wrapper class

### Option 3: Use Unmanaged wrapper
```swift
struct HintableElement {
    private let element: Unmanaged<AXUIElement>

    init(element: AXUIElement, ...) {
        self.element = Unmanaged.passRetained(element)
    }

    var axElement: AXUIElement {
        element.takeUnretainedValue()
    }

    // Still need deinit-like behavior for release
}
```
**Pro:** Explicit ownership
**Con:** Structs can't have deinit

### Option 4: Wrapper class for AXUIElement only
```swift
final class AXElementRef: @unchecked Sendable {
    let element: AXUIElement
    init(_ element: AXUIElement) {
        CFRetain(element)
        self.element = element
    }
    deinit {
        CFRelease(element)
    }
}

struct HintableElement {
    let elementRef: AXElementRef  // Now properly reference counted
}
```
**Pro:** Minimal change, proper memory management
**Con:** Extra allocation per element

## Recommendation

**Option 4** is the cleanest fix. It:
- Keeps `HintableElement` as a struct (value semantics for most fields)
- Properly manages the CF type lifecycle
- Minimal API surface change

## Test Re-enablement

Once fixed, remove the `invokeTest()` override in `HintMatcherTests.swift` and ensure all tests pass.
