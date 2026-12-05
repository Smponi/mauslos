# 0007 · Settings in `UserDefaults` via `@AppStorage` + JSON blobs

Status: Accepted, to be replaced ([roadmap § Hygiene](../roadmap.md#code-hygiene-and-swift-6)) · Date: 2025-12, migration added 2026-10

## Context

Settings are needed by SwiftUI views (two-way bindings), by mode controllers (through `SettingsProviding`) and by hot
paths (cursor speed per tick). Structured values (key map, click configs, VIM config) do not fit `@AppStorage` types.

## Decision

- `class UserSettings: ObservableObject, SettingsProviding`, singleton `UserSettings.shared`, in
  `Settings/UserSettings.swift`.
- Scalars: `@AppStorage` properties in `UserDefaults.standard`.
- Structured: `@Published` properties mirrored to JSON `Data` (`keyMapping`, `modeClickConfigData`,
  `vimModeConfigData` via `VIMModeConfigStoring`), written by explicit `update…`/`save…` methods.
- Upgrades: `SettingsMigration` (versioned by `settingsMigrationVersion`) runs first in `UserSettings.init`.
- Runtime-relevant changes are announced through `NotificationCenter` (`.vimSettingsChanged`,
  `.debugOverlaySettingChanged`); everything else is read live on next use.

## Consequences

- Easy to bind in SwiftUI; persistence is automatic for scalars.
- Three change channels (AppStorage, Published+JSON, notifications) — none of them complete. `@AppStorage` outside a
  view does not reliably publish; a setting added without a notification takes effect lazily.
- DI is partial: `MouseController`, `Logger`, runtime presentation and others read `UserSettings.shared` directly, so
  tests of those paths touch real defaults.
- Tests and the installed app share the `com.phil.mouseless` defaults domain (test host).
- Target: an `@Observable` store with a typed persistence adapter, one change stream, and value snapshots for hot
  paths. Key codes stay physical (`UInt16`), labels come from the active layout.

## References

- `Settings/UserSettings.swift`, `Settings/SettingsMigration.swift`, `Support/Protocols/SettingsProviding.swift`, `App/Notifications.swift`
- [ARCHITECTURE.md § Settings](../../ARCHITECTURE.md#9-settings)
