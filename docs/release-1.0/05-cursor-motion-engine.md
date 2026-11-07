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

- [x] Gleiche zurückgelegte Distanz pro Sekunde bei 60 Hz und 120 Hz (Test mit injizierter Uhr/Display-Link-Abstraktion).
      Beleg: `PointerMotionModelTests.testSameDistancePerSecondAt60And120HzAndWithDroppedFrames` (60 Hz = 120 Hz = 120 Hz
      mit jedem 5. Frame ausgelassen, auf 1e-6 pt), `MotionEngineTests.testFramesMoveByElapsedTimeNotByTick`
      (`ManualFrameDriver`); real gemessen 120,0 fps, 1.250,0 pt/s = Modell ([pointer-motion.md](../engineering/pointer-motion.md)).
- [x] 1-pt-Präzision mit Präzisionsmodifier erreichbar; 5K-Breite in < 1,5 s mit Rampe.
      Beleg: ⇧ = 125 pt/s ≈ 1,04 pt pro 120-Hz-Frame (`testPrecisionMovesAboutOnePointPerFrameAt120HzAndRestartsTheRamp`,
      `MotionEngineTests.testShiftAfterEntrySelectsPrecisionSpeed`); 5.120 pt in 1,48 s, 2.560 pt in 0,93 s
      (`testTapIsASmallStepAndLongHoldsCrossA5KPanelInUnderOneAndAHalfSeconds`).
- [ ] Hover-Effekte (Safari-Link-Hover, Finder-Tooltip) reagieren auf Tastaturbewegung (manuell). Offen — Bewegung postet
      jetzt `.mouseMoved` (`MouseControllerTests.testMoveToPostsMouseMovedAtClampedTargetWithoutModifiers`); Live-Check
      siehe Checkliste.
- [x] Klick-Tests prüfen Ereignisfolge inkl. clickState je Klickart (Mock-Poster).
      Beleg: `MouseControllerTests` (`RecordingMouseEventPoster`): Single 1/1, Double 1/1/2/2, Triple 1/1/2/2/3/3,
      Rechts/Mitte/Taste 5 inkl. Button-Nummer und Modifier.
- [x] Kein `UserSettings.shared` in `MouseController` (hält gar keine Settings mehr; Snapshot pro Halten in
      `EventTapManager+Motion`).

## Umgesetzt (Branch `claude/pointer-multimonitor-motion-59cc72`, [ADR 0009](../decisions/0009-pointer-geometry-and-motion.md))

- `PointerMotionModel` (rein): pt/s, 0,4× „Pointer speed“ für 120 ms, dann exponentiell (τ 0,4 s) bis 4×; exaktes
  Integral pro Frame (framerate-unabhängig), `dt` ≤ 50 ms, Vektor normalisiert, ⇧ = 0,1× konstant. `ScrollMotionModel`:
  alte Kurve zeitbasiert, Subpixel-Rest, Vorzeichen unverändert.
- `DisplayLinkFrameDriver`: `NSScreen.displayLink` des Displays unter dem Zeiger, `.common`-Modus, nur solange eine
  Bewegungs-/Scrolltaste gehalten ist; wechselt mit dem Zeiger das Display.
- `MouseController` postet `.mouseMoved` (Drag: `.leftMouseDragged` über `InteractionSession`), Warp nur als Fallback;
  Positions-Tracking 250 ms statt Work-Item pro Tick.
- Eine Klick-Engine `MouseClick(button, count, modifiers)`; `ClickPolicy.hoverLead` 20 ms für Hint/Grid/Action
  (Grid-50-ms und Hint-0-ms vereinheitlicht), Command-Layer klickt sofort. Duplikate entfernt.
- Settings: „Pointer speed“ (pt/s, Slow…Fast) + „Acceleration“, en/de; Migration v3 `cursorSpeed × 62,5`.
- Nicht umgesetzt: „Sprung“-Modifier (optional im Paket) — ⇧ ist belegt, ein weiterer Modifier im Layer bräche ADR 0008.

## Manuelle Verifikation (Checkliste)

Nach jedem Build Accessibility-Freigabe neu setzen (ad-hoc-Signatur, ADR 0004).

- [ ] Safari: Link per Tastatur anfahren → Hover-Unterstreichung + Statusleiste mit URL; Web-Menü mit `:hover` öffnet.
- [ ] Finder: Toolbar-Button anfahren und stehen lassen → Tooltip erscheint.
- [ ] 120-Hz-Display (ProMotion): Bewegung gleitet ohne Ruckeln; kurzer Tipp = kleiner Schritt; langes Halten quert
      den Bildschirm in < 1 s.
- [ ] 60-Hz-Monitor: gleiche Strecke pro Zeit wie auf 120 Hz (Gefühl), kein Stottern beim Wechsel zwischen Displays.
- [ ] ⇧ während der Bewegung: pixelgenaues Anfahren (z. B. Fenstergriff 1 pt breit); ⇧ loslassen → sanft schneller.
- [ ] Drag (Drag-Toggle) zwischen zwei Monitoren: Fenster folgt, Loslassen am Ziel.
- [ ] Hint- und Grid-Klick auf beiden Displays: Hover-Zustand sichtbar, Klick trifft.
- [ ] Scrollen (`B`/`V`, Scroll Mode `j`/`k`): gleiche Richtung wie vorher, gleichmäßig auf 120 Hz.
- [ ] Settings → General → Pointer: Slider/Toggle wirken beim nächsten Halten; deutsche Texte.
- [ ] Aktivitätsanzeige: Mouseless ohne gehaltene Taste ≈ 0 % CPU (kein laufender Display-Link).
