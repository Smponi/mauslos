# 0002 · Active session-level event tap on the main run loop

Status: Accepted, revisit planned ([Paket 06](../release-1.0/06-event-tap-threading.md)) · Date: 2025-12

## Context

Mouseless must *consume* key presses (otherwise bound keys would also type), so a listen-only tap is not enough.
Options: `.cghidEventTap` (lowest level, needs more privilege, sees events before key-repeat/remapping),
`.cgSessionEventTap` (per login session, after HID processing), `.cgAnnotatedSessionEventTap`. Routing state (modes,
controllers, overlays) is all MainActor code because the target compiles with default MainActor isolation.

## Decision

`CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, …)` in
`EventTapManager.start()`, run-loop source added to the main run loop, callback enters `MainActor.assumeIsolated` and
calls `handleEvent` synchronously. The mask includes key down/up and flags-changed plus scroll wheel and left/right/
other mouse buttons; mouse events are passed through unchanged and only invalidate hint preparation.

## Consequences

- Simple and race-free: routing reads mode state directly; no locks, no hops.
- **System-wide latency coupling:** every key press (and every scroll/click, because of the mouse mask) waits until
  Mouseless's main thread runs the callback. Main-thread stalls (SwiftUI layout, overlay construction) become typing
  lag in all apps; very slow callbacks make macOS send `tapDisabledByTimeout` (handled: cancel interaction, re-enable).
- Rule for contributors: nothing slow or blocking on the main thread, and no AX in the callback
  (`EventTapAccessibilityIsolationTests`).
- Planned direction: decision logic as a pure value state machine on a dedicated tap thread; mouse events in a
  separate listen-only tap; UI effects hopped to MainActor.

## References

- `Core/EventTapManager.swift`, `Core/EventTapManager+Routing.swift`
- [ARCHITECTURE.md § Threading](../../ARCHITECTURE.md#3-threading-and-isolation)
- Apple: [Quartz Event Services](https://developer.apple.com/documentation/coregraphics/quartz-event-services)
