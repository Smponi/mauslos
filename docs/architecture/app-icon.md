# App icon

> read_when: replacing the app icon, touching `AppIcon.appiconset`, or the menu bar status icon

## Status: PLACEHOLDER

`mouseless/Assets.xcassets/AppIcon.appiconset/*.png` is a **generated placeholder** (graphite squircle, light key cap,
cursor arrow, amber hint badge "F"). It exists so Finder, the Accessibility list, the onboarding drag tile and About
show a recognizable icon. Replace it with a designed Icon Composer (`.icon`) asset before the public 1.0 release.

Regenerate (all macOS sizes 16–1024 px, rewrites `Contents.json`):

```bash
swift scripts/generate-placeholder-icon.swift
```

The script draws vectors only. SF Symbols are deliberately not used: their license excludes app icons.

## Menu bar icon

The status item uses SF Symbols as template images (adapts to light/dark/tinted menu bars), one per state — see
`MenuBarStatus.symbolName`:

| State | Symbol |
|---|---|
| Active / starting / pausing | `cursorarrow.motionlines` |
| Paused by user | `cursorarrow.slash` |
| Needs Accessibility / cleanup failed | `exclamationmark.triangle` |

State is also spelled out in the status item's menu (symbol + text) and in the button's accessibility label/tooltip.
