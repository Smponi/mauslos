# Architecture Overview

Read when: changing mode routing, AX scanning, overlays, settings, permissions, or release-critical app boundaries.

This document describes the high-level architecture of Mouseless, its security implications, and key design decisions.

## Core Design

Mouseless acts as an **Event Interceptor** and **Input Synthesizer**. Architecture rests on three pillars:

1. **Input Monitoring (The Ears):** Intercept global keyboard events via `CGEventTap`.
2. **Mouse Control (The Hands):** Synthesize mouse events via `CGEvent`.
3. **UI Analysis (The Eyes):** Scan screen content via the Accessibility API (`AXUIElement`).

```mermaid
graph TD
    User[User Input] -->|CGEventTap| EventManager[EventTapManager]

    EventManager -->|VIM enabled?| VIMController[VIMModeController]
    VIMController -->|enterHint/Grid/Action/Scroll| EventManager

    EventManager -->|Hint Mode| HintController[HintModeController]
    EventManager -->|Grid Mode| GridController[GridModeController]
    EventManager -->|Action Mode| ActionController[ActionModeController]
    EventManager -->|Scroll Mode| ScrollController[ScrollModeController]
    EventManager -->|No Match| System[System Pass-through]

    HintController -->|Scan Request| ConcurrentScanner[ConcurrentAccessibilityScanner]
    ConcurrentScanner -->|AXUIElement| TargetApp[Target App]
    ConcurrentScanner -->|Hint Data| HintOverlay[HintOverlayWindow]

    ActionController -->|Scan Request| ActionScanner[ActionScanner]
    ActionScanner -->|Menu + AX| TargetApp

    ScrollController -->|Scan Request| ScrollScanner[ScrollAreaScanner]
    ScrollScanner -->|Native/Electron/Heuristic| TargetApp
    ScrollController -->|Selection UI| ScrollHighlight[ScrollHighlightOverlay]

    GridController -->|State Machine| GridOverlay[GridOverlayWindow]
    GridOverlay -->|Liquid Glass| User

    EventManager -->|Click/Move/Scroll| MouseController[MouseController]
    MouseController -->|CGEvent Post| System
```

## Tech Stack & Frameworks

### Why native frameworks?

Mouseless must be extremely performant and reach deep into the system. Cross-platform solutions (Electron etc.) lack access to low-level `CGEvent` APIs or would be too slow for real-time cursor rendering.

| Component | Framework | Rationale |
|-----------|-----------|-----------|
| **Core Logic** | `Foundation` / `Swift` | Type safety, concurrency (`async/await`, strict Swift 6). |
| **Input** | `CoreGraphics` (`CGEventTap`) | Only API that can intercept global input *before* other apps. |
| **UI Scanning** | `ApplicationServices` (`AXUIElement`) | Access to the UI tree (DOM-like) of third-party apps. |
| **Overlay UI** | `AppKit` + `SwiftUI` | `NSWindow` for transparent overlays, `SwiftUI` for declarative UI. |
| **Liquid Glass** | `SwiftUI` (macOS 26+) | `GlassEffectContainer`, `.glassEffect()` for modern UI. |

## SwiftUI / AppKit Boundaries

Mouseless is a macOS app, so the imperative bridge is AppKit rather than UIKit.
SwiftUI owns settings, labels, overlays, and declarative view composition. AppKit
is intentionally limited to system edges SwiftUI does not model cleanly:

- `NSWindow` overlay hosts for hint, grid, action, scroll, status, onboarding, and VIM indicators.
- `NSStatusItem`, `NSPopover`, and app lifecycle hooks in `AppDelegate`.
- Global event interception via `CGEventTap`.
- Accessibility tree access via `AXUIElement`.
- Launch-at-login and notification observers.

Keep future bridges narrow: wrap the AppKit object at the boundary, pass value
state into SwiftUI views, and avoid letting `NSWindow`, `AXUIElement`, or
`NSStatusItem` leak through unrelated UI layers.

## Permissions & Security

Mouseless requires broad permissions because it monitors and controls user input.

### 1. Accessibility

- **Required for:** `CGEventTap` (keyboard reading) and `AXUIElement` (screen reading).
- **Without it:** App launches but receives no events and can't scan windows.
- **Check:** `AXIsProcessTrusted()` — must return `true` before starting the event tap.
- **Settings URL:** `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`

### 2. Input Monitoring

- **Required for:** `CGEventTap` at `.cgSessionEventTap` on macOS 10.15+.
- **Without it:** `CGEvent.tapCreate` returns `nil` even when Accessibility is granted. This is a separate TCC category.
- **Distinction:** `.cgSessionEventTap` intercepts the event *stream* (before delivery); `.cghidEventTap` intercepts at the HID driver level. Mouseless uses `.cgSessionEventTap` for lower latency.
- **Settings URL:** `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_InputMonitoring`

### 3. App Sandbox — Disabled

- **Status:** ❌ Must be OFF.
- **Reason:** Sandbox isolates processes. Mouseless *must* perform IPC with other apps (Xcode, Chrome, Finder) to read their buttons and links. With sandbox active, macOS blocks every `AXUIElement` call with `AXErrorCannotComplete -25211`.

### 4. Secure Input Limitation

- When a password field has focus, macOS activates "Secure Input."
- `CGEventTap` is temporarily disabled by the system — Mouseless cannot intercept keyboard input in this mode. This is a macOS security feature, not a bug.

### 5. `AXEnabledChanged` Notification

- When the user revokes Accessibility in System Settings, `DistributedNotificationCenter` posts `com.apple.AXEnabledChanged`.
- `AppDelegate` observes this and calls `eventTapManager.stop()` to cleanly shut down.

## Project Structure

```text
mouseless/
├── App/                      # LaunchAtLoginManager, Notifications, SettingsWindowManager
├── Core/                     # EventTapManager base, routing/actions/modes/delegates, MouseController, settings, Logger
│   └── Protocols/            # DI protocols: MouseControlling, SettingsProviding, *ModeControlling
├── HintMode/                 # Scanner base + tree/clickability/post-process extensions, HintModeController, overlay, cache
├── GridMode/                 # GridModeController, GridOverlayWindow, GridTypes
├── ActionMode/               # ActionModeController, ActionScanner, ActionItem, ActionOverlayWindow
├── ScrollMode/               # ScrollModeController, ScrollAreaScanner, ScrollHighlightOverlay
├── VIM/                      # VIMModeController, VIMTypes, VIMIndicatorWindow
├── UI/                       # Settings root plus focused General/Grid/Scroll/Keybinding/Click/VIM panes
├── Shared/                   # AXElementRef (CF ref-count wrapper)
├── Debug/                    # AccessibilityTreeDumper
└── Resources/                # Assets.xcassets, Info.plist
```

## Dependency Injection

All core components use protocol-based DI for testability:

- `MouseControlling` — mouse operations
- `SettingsProviding` — settings access
- `HintModeControlling` / `GridModeControlling` / `ActionModeControlling` / `ScrollModeControlling` — mode controllers

`EventTapManager` accepts all dependencies via its full initializer; the convenience `init` wires up production defaults.

## References

- [Quartz Event Services (CGEvent)](https://developer.apple.com/documentation/coregraphics/quartz_event_services)
- [Accessibility API (AXUIElement)](https://developer.apple.com/documentation/applicationservices/axuielement_information)
- [TCC / Privacy (Input Monitoring)](https://developer.apple.com/documentation/bundleresources/information_property_list/nsinputmonitoringusagedescription)
