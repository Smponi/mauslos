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

- [ ] Pure Tests mit Frame-Fixtures: nebeneinander (gleiche/unterschiedliche Höhe), übereinander, links-oberhalb, negativ-origin.
      Für jede Anordnung: Clamp, Grid-Zellmitte, Hint-Ziel → korrekter CG-Punkt.
- [ ] Manuell: Laptop + externer Monitor oben und daneben: Bewegung über alle Kanten, Grid-Klick auf beiden Displays, Hint-Klick.
- [ ] `docs/multi-monitor.md` + README-Limitation aktualisiert (Limitation entfernen, wenn erfüllt).

## Nicht-Ziele

Spaces-/Fullscreen-Spezialfälle über `.fullScreenAuxiliary` hinaus.
