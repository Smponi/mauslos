# 03 · Multi-Monitor-Koordinaten — P0

> read_when: Cursor-Clamping, Grid-Zielpunkte, Overlays über mehrere Displays, AX-Frames ↔ AppKit

## Problem

Zwei Koordinatensysteme werden vermischt:

- **CG/AX global**: Ursprung oben-links des Primärdisplays, y wächst nach unten (`CGEvent.location`, `CGWarpMouseCursorPosition`, AX-Frames).
- **AppKit**: Ursprung unten-links des Primärdisplays, y wächst nach oben (`NSScreen.frame`, `NSEvent.mouseLocation`).

Befunde:

1. `MouseController.moveTo` clamped einen **CG-Punkt** gegen **`NSScreen.frame`s** (`ScreenGeometry.clampToClosestScreen`).
   Auf dem Primärdisplay deckungsgleich, auf Displays **über/unter** dem Primärdisplay oder bei **unterschiedlichen Höhen**
   falsch → Cursor erreicht oberes Display nicht / springt an die falsche Kante; Hint-Klicks landen daneben.
2. Grid nutzt `screen.frame` (AppKit) als `GridConfiguration.screenFrame`; `cellCenter` liefert daraus Punkte, die als CG-Punkte
   an `moveTo` gehen. Beispiel MacBook 1512×982 + externer 2560×1440 unten bündig: Zielpunkt um 458 pt verschoben.
3. `GridOverlayWindow` initialisiert mit `NSScreen.main` (Display mit Key-Window, nicht unter dem Cursor) — wird später korrigiert, aber Smell.
4. Hint/Scroll-Overlays spannen **ein Fenster über die Desktop-Union**. Bei L-förmigen Anordnungen große transparente Fläche,
   Fenster > max. Texturgröße möglich, ein Display mit anderer Skalierung/HDR teilt Backing. Pro-Display-Fenster sind robuster.

`docs/multi-monitor.md` behauptet, Clamping arbeite auf „real displays“ — korrekt benannt, falsches System.

## Belege

- [ScreenGeometry.swift:92](../../mouseless/Core/ScreenGeometry.swift) — `clampToClosestScreen` nutzt `screenFrames()` (AppKit)
- [MouseController.swift:64](../../mouseless/Core/MouseController.swift) — Warp mit diesem Ergebnis
- [GridModeController.swift:49](../../mouseless/GridMode/GridModeController.swift) — `GridConfiguration(screenFrame: screen.frame)`
- [GridTypes.swift:50](../../mouseless/GridMode/GridTypes.swift) — `cellCenter`
- [GridOverlayWindow.swift:23](../../mouseless/GridMode/GridOverlayWindow.swift) — `NSScreen.main`
- [HintOverlayWindow.swift:23](../../mouseless/HintMode/HintOverlayWindow.swift) — Desktop-Union-Fenster

## Umsetzung (Leitplanken)

1. Typsicherheit statt Disziplin: zwei Wrapper-Typen (z. B. `GlobalTopLeftPoint`/`AppKitPoint` bzw. Rect) mit expliziten
   Konvertern in `ScreenGeometry`. `MouseControlling` akzeptiert nur den CG-Typ. Compiler verhindert Mischung.
2. Clamping gegen `accessibilityScreenFrames()` (existiert bereits). Grid rechnet lokal und konvertiert einmal.
3. Pro-Display-Overlayfenster (Pool, wiederverwendet), Neuaufbau bei `didChangeScreenParametersNotification`.
4. Display-Wechsel während aktivem Mode → Mode sauber abbrechen.

## Akzeptanzkriterien

- [x] Pure Tests mit Frame-Fixtures: nebeneinander (gleiche/unterschiedliche Höhe), übereinander, links-oberhalb, negativ-origin.
      Für jede Anordnung: Clamp, Grid-Zellmitte, Hint-Ziel → korrekter CG-Punkt.
      Beleg: `DisplayGeometryTests` (7 Anordnungen in `DisplayArrangement`: rechts gleich hoch, rechts höher unten/oben
      bündig, oberhalb, unterhalb, diagonal links-oberhalb, links mit negativem Ursprung + Skalierung 1×; je Clamp,
      Kantenübergang per `step`, Grid-Zellmitte/-Subposition, Hint-Zielpunkt + lokales Overlay-Rect),
      `GridModeMultiDisplayTests` (Controller-Pfad bis zum Delegate-`GlobalPoint`), `HintOverlayDrawingTests`
      (ein Fenster je Display, Wiederverwendung, Neuaufbau nach Abstecken), `EventTapManagerTests`
      (Display-Wechsel bricht Mode + Drag ab).
- [ ] Manuell: Laptop + externer Monitor oben und daneben: Bewegung über alle Kanten, Grid-Klick auf beiden Displays, Hint-Klick.
      Offen — braucht echte Hardware, siehe Checkliste unten.
- [x] `docs/multi-monitor.md` + README-Limitation aktualisiert (Limitation entfernt).

## Umgesetzt (Branch `claude/pointer-multimonitor-motion-59cc72`)

- `Core/GlobalGeometry.swift`: `GlobalPoint`/`GlobalRect` (CG/AX) und `AppKitPoint`/`AppKitRect`. Rohwerte nur über
  `init(global:)`/`init(appKit:)`. `MouseControlling`, `InteractionSession`, Hint-/Grid-Delegates und
  `ScrollModeControlling.scrollTargetPoint` nehmen nur `GlobalPoint`. Harte Invariante 8 in `AGENTS.md`.
- `Core/DisplayGeometry.swift`: reiner Snapshot (Primärdisplay zuerst), einzige Konvertierung, `clamp`, kantenbewusstes
  `step` (ersetzt die alte `intendedPosition`: kein Springen zum „nächsten“ Display mehr, Gleiten an offenen Kanten,
  Naht-Toleranz 2 pt), `localRects` für Overlays. `ScreenGeometry.current` cached ihn bis
  `didChangeScreenParametersNotification`.
- Grid: Zielbildschirm = Display unter dem Zeiger (`displayUnderCursor`, injizierbar), Zellen lokal (oben-links),
  genau eine Konvertierung in `cellCenter`/`positionInCell`; `GridOverlayWindow` ohne `NSScreen.main`.
- `UI/DisplayOverlayPool.swift`: ein Fenster je Display, nach Display-ID wiederverwendet; `HintOverlay`,
  `ScrollHintOverlay`, `ScrollHighlightOverlay` nutzen ihn. Displays ohne Ziele: Fenster ausgeblendet. Renderer
  unverändert (gleiche `HintOverlayDrawingView`, Elemente pro Display vorgefiltert).
- `Core/EventTapManager+Displays.swift`: Display-Wechsel während Hint/Grid/Action/Scroll → Abbruch wie Escape,
  Drag losgelassen (`CleanupReason.displayReconfiguration`); Command-Layer-Bewegung läuft weiter.

## Manuelle Verifikation (Checkliste)

Nach jedem Build Accessibility-Freigabe neu setzen (ad-hoc-Signatur, ADR 0004).

- [ ] MacBook + externer Monitor **rechts daneben, unten bündig** (höher als das MacBook): Zeiger per Tastatur über die
      gemeinsame Kante hin und zurück; nach oben über dem MacBook stoppt er an der Oberkante (kein Sprung).
- [ ] Externer Monitor **oberhalb**: Zeiger erreicht den oberen Monitor per Tastatur, über die ganze Breite.
- [ ] Grid auf beiden Displays: Zelle oben links und unten rechts klicken — Klick trifft die Zellmitte.
- [ ] Hint auf beiden Displays: Badges sitzen an den Zielen, Klick trifft; ein Ziel an der Displaykante zeigt sein Badge.
- [ ] Gemischte Skalierung (Retina + Nicht-Retina): Badges scharf auf beiden Displays.
- [ ] Display abstecken während Hint aktiv: Hints verschwinden, Mode beendet, nächster Hint-Aufruf funktioniert.
- [ ] Clamshell zu/auf mit externem Monitor während Grid aktiv: kein Hänger, kein Crash.

## Nicht-Ziele

Spaces-/Fullscreen-Spezialfälle über `.fullScreenAuxiliary` hinaus.
