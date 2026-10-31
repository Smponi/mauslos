# Mouseless 1.0 — Arbeitspakete für Agenten

> read_when: 1.0-Release planen, einem Agenten ein Paket zuweisen, Priorität eines Fixes einschätzen

Quelle: Senior-Review vom 2026-10-31 ([HTML-Report](../reviews/2026-10-31-senior-apple-review.html)).
Stand Code: `7c4466e` (master). Gate zum Review-Zeitpunkt grün: SwiftLint 0, SwiftFormat 0, 234 Tests (10 opt-in skipped), 0 Fehler.

Tag `v1.0.0` existiert (`cfce568`, Mai 2026), 61 Commits dahinter. Kein Release ist als 1.0 draußen.
Empfehlung: Tag nicht wiederverwenden. Nächster öffentlicher Build = `1.0.0` erst nach allen P0; Zwischenstände als `0.9.x`
oder `1.0.0-rc.N` taggen (Tag `v1.0.0` ggf. löschen/umbenennen — nur nach Absprache, siehe CLAUDE.md „Git“).

## Pakete

| # | Paket | Prio | Abhängig von | Parallel ok |
|---|---|---|---|---|
| 01 | [Distribution, Signing, Updates](01-distribution-signing-updates.md) | **P0** | — | ja |
| 02 | [Aktivierung, Defaults, Tastenkonflikte](02-activation-defaults-input-conflicts.md) | **P0** | — | ja (nicht mit 08 gleichzeitig: `UserSettings.swift`) |
| 03 | [Multi-Monitor-Koordinaten](03-multi-monitor-coordinates.md) | **P0** | — | ja (nicht mit 05: `MouseController.swift`) |
| 04 | [First Run, Permissions, Polish](04-first-run-permissions-polish.md) | **P0** | 02 (Defaults im Onboarding zeigen) | nach 02 |
| 05 | [Cursor-Bewegungs-Engine](05-cursor-motion-engine.md) | P1 | 03 | nach 03 |
| 06 | [Event-Tap-Threading & Mausereignisse](06-event-tap-threading.md) | P1 | — | ja (Routing-Datei: nicht mit 02 gleichzeitig) |
| 07 | [Hint-Feedback & Type-ahead](07-hint-feedback-typeahead.md) | P1 | — | ja |
| 08 | [Scroll-Semantik & Settings-Copy](08-scroll-semantics-settings.md) | P1 | — | nach 02 |
| 09 | [Barrierefreiheit](09-accessibility.md) | P1 | 04 | nach 04 |
| 10 | [Code-Hygiene & Swift 6](10-codebase-hygiene-swift6.md) | P2 | 02–08 gemerged | zuletzt |
| 11 | [CI & Dokumentation](11-ci-and-docs.md) | P1 (CI) / P2 (Docs) | — | ja |

## Definition of Done für 1.0

- Alle P0-Pakete gemerged, Akzeptanzkriterien abgehakt.
- Release-Artefakt: Developer-ID-signiert, notarisiert, gestapelt; Update via Sparkle von `0.9.x → 1.0.0` verifiziert.
- Frischer Mac-User: Download → Permission → erste Hint-Aktion in **< 2 min**, ohne Settings zu öffnen.
- Accessibility-Freigabe überlebt ein Update (kein erneutes Hinzufügen).
- Multi-Monitor (Laptop + größerer externer Monitor, nebeneinander **und** übereinander): Hint/Grid/Bewegung treffen.
- Deutsche und US-Tastatur: Tippen von `€`, `@`, `å`, `ø`, `¨`, `⌘⌥I` unverändert.
- CI blockiert bei Lint-/Format-/Testfehlern.

## Arbeitsregeln für Agenten (immer mitgeben)

```text
Repo: /path/to/mauslos. Erst CLAUDE.md + docs/release-1.0/README.md + dein Paket lesen.
Nur die Dateien deines Pakets ändern. Kein Branchwechsel ohne Freigabe. Conventional Commits.
Vor Übergabe: swiftlint lint --strict; swiftformat . --lint;
xcodebuild test -scheme mouseless -destination 'platform=macOS'.
Regressionstest für jeden Bug. Docs mitziehen (ARCHITECTURE.md / docs/*.md), keine toten Referenzen.
Abschluss: Akzeptanzkriterien einzeln abhaken, offene Punkte benennen, manuelle Verifikation beschreiben.
```

## Prompt-Vorlage

```text
Arbeite Paket docs/release-1.0/NN-<name>.md ab. Halte dich an „Arbeitsregeln für Agenten“ in docs/release-1.0/README.md.
Lies zuerst alle im Paket verlinkten Dateien. Wenn ein Akzeptanzkriterium technisch nicht erreichbar ist, stoppe und
beschreibe 2–3 Optionen mit Trade-offs statt einen Workaround einzubauen.
```
