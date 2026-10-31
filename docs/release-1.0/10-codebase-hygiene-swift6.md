# 10 · Code-Hygiene & Swift 6 — P2

> read_when: Aufräumen, Swift-6-Migration, DI, Settings-Modell

Erst nach 02–08, um Merge-Konflikte zu vermeiden.

## Befunde

1. **Template-Reste kompilieren mit:** `ContentView.swift` + `Item.swift` (SwiftData `@Model`) — linkt SwiftData ohne Nutzen (HYG-01).
2. **Toter Code:** `Core/KeyBindings.swift` (eigene Keymap inkl. `Z/X/D/F/[`-Bindings, die nirgends gelten) — nur `character(for:)`
   wird von `HintModeController.handleKey` genutzt, das im Produktcode nirgends aufgerufen wird. `KeyBindingsTests` und
   `ActionTests` testen damit toten Code und blähen die Testzahl auf. Verwirrt jeden neuen Agenten.
3. **Magic Keycodes** (`0x35`, `0x33`, `0x31`, `0x24`, `0x05` …) verteilt über Routing/Grid/Hint/Scroll. Ein `KeyCode`-Enum.
4. **Vierfach duplizierter VIM-Exit-Block** in `EventTapManager+Modes` (Hint/Grid/Action/Scroll).
5. **Settings-Modell:** `UserSettings` ist `ObservableObject` mit `@AppStorage`-Properties (AppStorage außerhalb von Views
   publiziert nicht zuverlässig) + manuelle JSON-Blobs + `NotificationCenter`-Signale. CLAUDE.md behauptet `@Observable`.
   Ziel: `@Observable`-Store mit typisiertem Persistenz-Layer und einem Änderungsstrom.
6. **Singleton-Zugriffe trotz DI:** `UserSettings.shared` in `MouseController`, `MouselessRuntimePresentation`, Views;
   `MouseController.shared` in `StatusOverlay`.
7. **Swift 5 Language Mode** (`SWIFT_VERSION = 5.0`) mit Default-MainActor-Isolation. Test-Fixture warnt bereits vor Swift-6-Fehlern.
   (ARC-01 offen.)
8. **Kommentare/Strings auf Deutsch im Code** („Neu: Vektor-basierte Bewegung“, „in 2 sekunden“, „Persistence Fix“, „Hack um an das NSWindow …“).
9. **Repo-Artefakte:** `default.profraw` (getrackt), `.pnpm-store/` im Root ungetrackt (gehört in `.gitignore`), `.DS_Store` in `mouseless/`.
10. `@unchecked Sendable` am `EventTapInvalidationRelay` mit `@MainActor weak var` — begründen oder durch `Mutex`-Box ersetzen.

## Belege

- [Item.swift](../../mouseless/Item.swift), [ContentView.swift](../../mouseless/ContentView.swift)
- [KeyBindings.swift:3](../../mouseless/Core/KeyBindings.swift)
- [EventTapManager+Modes.swift](../../mouseless/Core/EventTapManager+Modes.swift)
- [UserSettings.swift:47](../../mouseless/Core/UserSettings.swift)
- [project.pbxproj:381](../../mouseless.xcodeproj/project.pbxproj)

## Vorgehen

1. Löschen: Template, KeyBindings (nach Umzug von `character(for:)` falls noch gebraucht), profraw; `.gitignore` ergänzen.
2. `KeyCode`-Enum + Ersetzung (rein mechanisch, eigener Commit).
3. Settings auf `@Observable` + Persistenz-Adapter; Snapshot für Hot Paths (Paket 05).
4. Swift 6: `SWIFT_STRICT_CONCURRENCY=complete` als Warnungen → Fixes → `SWIFT_VERSION = 6`. Pro Modul ein Commit.

## Akzeptanzkriterien

- [ ] Kein SwiftData-Import, keine `KeyBindings`-Referenz.
- [ ] `grep -nE "0x(35|33|31|24)" mouseless/` nur noch in `KeyCode`.
- [ ] Build in Swift 6 ohne Warnungen; Tests grün, TSan-Lauf grün.
- [ ] Keine deutschsprachigen Code-Kommentare.
