# 05 · Cursor-Bewegungs-Engine — P1

> read_when: Tastatur-Cursorbewegung, Scroll-Ticks, Drag-Bewegung, Klick-Synthese

Voraussetzung: Paket 03 (Koordinatentypen) gemerged.

## Problem

1. **Keine Beschleunigung, keine Präzision.** Konstante `cursorSpeed` (Default 20 pt/Tick ≈ 1.250 pt/s). Über einen 5K-Monitor ~4 s,
   gleichzeitig nie feiner als 20 pt. Entweder zu langsam oder zu grob — der Hauptgrund, warum Keyboard-Mouse frustriert.
   Scroll hat bereits eine Rampe, Cursor nicht.
2. **Takt nicht display-synchron.** `DispatchSourceTimer` 16 ms + 8 ms Leeway auf Main; Geschwindigkeit = Pixel pro Tick →
   verspätete Ticks = langsamer; auf 120-Hz-Displays sichtbares Ruckeln. (Altbefund MOV-03, offen.)
3. **Warp statt Mausereignis.** `CGWarpMouseCursorPosition` erzeugt **kein** `mouseMoved` → Hover/Tooltips/Web-Hover-Menüs reagieren nicht;
   nach Warp kann lokale Ereignisunterdrückung greifen. Diagonale ist √2 schneller (Kommentar sagt es selbst).
4. **Pro Tick** `DispatchWorkItem` cancel/neu (Positions-Cache) und `UserSettings.shared`-Reads (MOV-01/02, offen).
5. **Klick-Synthese:** Single-Click setzt `mouseEventClickState` nicht explizit; Down/Up ohne Abstand; Grid wartet 50 ms, Hint 0 ms —
   inkonsistent. Doppel-/Dreifachklick-Code dreifach dupliziert (`doubleClick`, `performDoubleClick`, `performTripleClick`).
6. DI-Bruch: `MouseController` liest `UserSettings.shared` direkt statt `SettingsProviding`.

## Belege

- [MouseController.swift:43](../../mouseless/Core/MouseController.swift) — `baseSpeed` linear
- [MouseController.swift:47](../../mouseless/Core/MouseController.swift) — „Einfachheitshalber hier linear“
- [MouseController.swift:64](../../mouseless/Core/MouseController.swift) — Warp
- [MouseController.swift:87](../../mouseless/Core/MouseController.swift), [:329](../../mouseless/Core/MouseController.swift) — Klick-Duplikate
- [MouseController.swift:368](../../mouseless/Core/MouseController.swift) — `postMouseEvent` ohne clickState
- [EventTapManager+Actions.swift:115](../../mouseless/Core/EventTapManager+Actions.swift) — 16-ms-Timer
- [EventTapManager+Delegates.swift:166](../../mouseless/Core/EventTapManager+Delegates.swift) — 50-ms-Delay (nur Grid)

## Umsetzung (Leitplanken)

1. Zeitbasiertes Modell: `v(t)` in pt/s mit Rampe (Start langsam, nach ~150 ms Halten exponentiell bis Max), `dt` aus Display-Link
   (`NSScreen.displayLink(target:selector:)` des Zielbildschirms), `dt` nach Pausen kappen, Subpixel-Akkumulator.
   Link nur aktiv, solange Bewegungs-/Scrolltaste gehalten.
2. Präzisionsmodifier (z. B. ⇧ halten = 1/4 Geschwindigkeit) und optional „Sprung“-Modifier.
3. Vektor normalisieren.
4. Statt Warp: `.mouseMoved` (bzw. `.leftMouseDragged` während Drag) posten, Position im Event. Warp nur als Fallback.
5. Klick-Engine: eine Funktion `(button, count, modifiers)` mit korrektem `clickState`, konfigurierbarem Inter-Event-Delay (Default klein, z. B. 0–10 ms),
   gleiche Policy für Hint/Grid/Normal.
6. Settings in Value-Snapshot cachen, bei Änderung aktualisieren.

## Akzeptanzkriterien

- [ ] Gleiche zurückgelegte Distanz pro Sekunde bei 60 Hz und 120 Hz (Test mit injizierter Uhr/Display-Link-Abstraktion).
- [ ] 1-pt-Präzision mit Präzisionsmodifier erreichbar; 5K-Breite in < 1,5 s mit Rampe.
- [ ] Hover-Effekte (Safari-Link-Hover, Finder-Tooltip) reagieren auf Tastaturbewegung (manuell).
- [ ] Klick-Tests prüfen Ereignisfolge inkl. clickState je Klickart (Mock-Poster).
- [ ] Kein `UserSettings.shared` in `MouseController`.
