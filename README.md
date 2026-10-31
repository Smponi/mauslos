# Mouseless for macOS

Mouseless is a native macOS menu bar app for keyboard-driven cursor control. The V1 core is Hint, Grid, Action,
Scroll, and the stable runtime that owns them.

Status: pre-1.0, active development.

## Features

- Native global keyboard interception via `CGEventTap`
- Mouse movement, left click, right click, double click, drag toggle, and scrolling
- Hint Mode for clickable UI elements across native apps and many Electron/browser apps
- Grid Mode for two-step spatial targeting with keyboard-only cursor placement
- Action Mode for searchable on-screen actions plus optional menu bar actions
- Scroll Mode for choosing a scrollable area, then driving it with keyboard commands
- Experimental VIM preview, disabled by default and planned for a production-ready V2 redesign
- Configurable activation shortcut with 1-3 modifier keys
- Configurable keybindings, click mappings, hint characters, and per-mode settings
- Launch at login, structured logging, debug overlay, and menu bar controls

## What It Does

- Native global keyboard interception via `CGEventTap`
- Mouse movement, click, right click, double click, drag toggle, and scrolling
- Hint Mode for clickable UI elements across native and many Electron/browser apps
- Grid Mode for two-step spatial targeting
- Action Mode for searchable on-screen actions plus optional menu bar actions
- Scroll Mode for picking a scrollable area, then driving it with keyboard commands
- Experimental, opt-in VIM preview with insert/normal/pending states and on-screen indicator
- Launch at login, structured logging, configurable keybindings, and settings UI

## Platform

- macOS 26+
- Swift 5 language mode; Accessibility concurrency is structured for incremental Swift 6 migration
- AppKit + SwiftUI
- Menu bar app (`LSUIElement = true`)

## Current Limitations

- Not 1.0 yet
- Multi-monitor support is not complete; several overlays and scan paths still assume the primary screen
- Secure Input disables the event tap in password fields and similar secure contexts
- Electron and web apps are improved, but still rely on heuristics in some cases
- Performance is good in many apps, but Xcode remains the main stress case
- VIM Mode is not production-ready. It can cause unexpected or duplicated actions, remains disabled by default, and
  must be redesigned before V2 production release.

## Build

```bash
xcodebuild build -scheme mouseless -destination 'platform=macOS'
```

## Test

```bash
xcodebuild test -scheme mouseless -destination 'platform=macOS'
swiftlint lint --strict
swiftformat . --lint
```

## Permissions

Mouseless needs:

- Accessibility
- Input Monitoring

App Sandbox must stay disabled or cross-process Accessibility calls fail.

First run (no relaunch needed):

1. Fresh installs, or launches without Accessibility trust, open the setup guide: Welcome → Accessibility →
   Activation Keys → Practice → Done.
2. While the guide is visible, Mouseless polls trust every second and starts itself as soon as access is granted.
3. Only if the keyboard tap still fails despite trust does the guide show Input Monitoring / `tccutil reset` help.
4. The practice step ends with a real hint click on a target button.
5. Revoking Accessibility pauses Mouseless and reopens the guide; re-granting resumes without a relaunch.

Reopen any time via the menu bar popover → **Setup Guide…**. For screenshots/QA:
`-MouselessForceOnboarding YES -MouselessOnboardingStep practice`.

More detail: [Permissions Reference](docs/permissions.md)

## Default Controls

Activation defaults to holding `Option`. The activation shortcut is configurable and can use 1-3 modifier keys. The
setup guide recommends `Control + Option` (or `Control + Shift` while VoiceOver runs) because `Option` alone also types
characters such as `€`, `@` and accents.

Default bindings from `UserSettings.defaultKeyMapping`:

| Key | Action |
|-----|--------|
| `Y` | Move Left |
| `U` | Move Down |
| `I` | Move Up |
| `O` | Move Right |
| `Space`, `Q` | Left Click |
| `E` | Right Click |
| `B` | Scroll Up |
| `V` | Scroll Down |
| `A` | Action Mode |
| `F` | Hint Mode |
| `G` | Grid Mode |
| `S` | Scroll Mode |

Upgrades gain `F`/`G`/`S` only where the key is free and the mode is not bound yet (`SettingsMigration`). Drag variants
remain configurable in Settings. VIM settings remain visible as an experimental opt-in; new installations default to
off, while an existing explicit opt-in is preserved. Policy, runtime invariants, and V2 risk:
[docs/vim-mode.md](docs/vim-mode.md).

## Documentation

- [Architecture Overview](ARCHITECTURE.md)
- [Implementation Details](IMPLEMENTATION.md)
- [Interaction Session Lifecycle](docs/interaction-lifecycle.md)
- [Permissions Reference](docs/permissions.md)
- [App Icon (placeholder)](docs/app-icon.md)
- [VIM Mode](docs/vim-mode.md)
- [Scroll Mode](docs/scroll-mode.md)
- [Hint Mode Optimization Plan](docs/OPTIMIZATION_PLAN.md)
- [Scanning Future Strategy](docs/scanning-future-strategy.md)
- [Releasing](docs/RELEASING.md)
