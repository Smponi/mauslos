# 04 · First Run, Permissions, Polish — P0

> read_when: Onboarding, Permission-Flow, Menüleiste, Debug-Overlay, App-Icon

## Problem

1. **Debug-Overlay ist standardmäßig an.** `showDebugOverlay = true` → bei jedem Start schwebt ein Debug-HUD oben rechts.
   (Altbefund UI-02, weiter offen.)
2. **Kein App-Icon.** `AppIcon.appiconset` enthält nur `Contents.json`, keine Bilder. Nutzer sucht in der Accessibility-Liste
   nach einem generischen Icon; Onboarding-Drag-Tile zeigt dasselbe.
3. **Neustart-Pflicht nach Freigabe.** Accessibility-Observer reagiert nur auf Entzug (`if !isTrusted`), nicht auf Erteilung.
   Onboarding fordert „Restart & Get Started“ (Shell-`sleep 0.5; open`). Alert-Texte sagen „relaunch“.
4. **Onboarding lehrt nichts.** Nach der Permission kommt nur die Shortcut-Auswahl. Kein „Probier’s aus“, kein Cheat-Sheet.
   Gerade bei einem Tastatur-Tool entscheidet die erste Minute über Bindung.
5. **Stille Fehlschläge.** 0 Hints → Mode bricht ohne sichtbares Feedback ab (nur Log).
6. Menüleisten-Icon zeigt Status nicht (aktiv/pausiert); Status im Popover nur über rot/grünen Punkt (Farbe allein).
7. `ActionOverlayWindow` → `fatalError("No screen available")` bei leerem `NSScreen.screens` (Display-Rekonfiguration, Clamshell).
8. UI-Strings gemischt Deutsch/Englisch (z. B. Scroll-Settings), keine String-Catalogs.

## Belege

- [UserSettings.swift:87](../../mouseless/Core/UserSettings.swift) — `showDebugOverlay = true`
- [MouselessRuntimePresentation.swift](../../mouseless/App/MouselessRuntimePresentation.swift) — zeigt HUD bei `show()`
- [Assets.xcassets/AppIcon.appiconset](../../mouseless/Assets.xcassets/AppIcon.appiconset/Contents.json)
- [AppDelegate.swift:225](../../mouseless/AppDelegate.swift) — nur Entzug behandelt
- [OnboardingWindow.swift:189](../../mouseless/UI/OnboardingWindow.swift) — Relaunch-Hack
- [HintModeDelegate.swift:300](../../mouseless/HintMode/HintModeDelegate.swift) — „No clickable elements found“ nur geloggt
- [MenuBarView.swift:40](../../mouseless/UI/MenuBarView.swift) — Status nur Farbe
- [ActionOverlayWindow.swift:15](../../mouseless/ActionMode/ActionOverlayWindow.swift) — `fatalError`

## Umsetzung (Leitplanken)

1. `showDebugOverlay` Default `false`; Migration: bestehende Nutzer mit nie angefasstem Wert ebenfalls auf `false`.
2. App-Icon in allen macOS-Größen (macOS-26-Stil, Icon Composer `.icon` oder klassisches Set). Menüleisten-Template-Image
   mit Statusvariante (aktiv / pausiert / Fehler).
3. Während Onboarding Trust pollen (z. B. 1 s Timer, nur solange Fenster offen) **und** Tap-Erstellung erneut versuchen.
   Nur wenn Tap trotz Trust scheitert → gezielter Hinweis (Input Monitoring / tccutil-Reset-Anleitung). Kein Pflicht-Neustart.
4. Onboarding Schritt 3: interaktive Übungsfläche (eigenes Fenster mit Buttons) — „Halte ⌥, drück F, tipp das Label“.
   Erfolgserlebnis messbar (lokal, kein Tracking).
5. Kurz-HUD für Fehler-/Leerzustände („Keine klickbaren Elemente — Grid nutzen? G“), respektiert Reduce Motion.
6. Cheat-Sheet: Aktivierungstaste länger halten (z. B. 600 ms ohne weitere Taste) blendet Keymap-Overlay ein.
7. `fatalError` → Mode-Abbruch mit Log.
8. String Catalog (`Localizable.xcstrings`), Basissprache Englisch, Deutsch als zweite Sprache; alle UI-Strings migrieren.

## Akzeptanzkriterien

- [ ] Frischer Account: kein Debug-HUD sichtbar.
- [ ] Icon in Finder, Accessibility-Liste, Onboarding, About sichtbar.
- [ ] Freigabe erteilen → Mouseless startet innerhalb von ≤ 2 s ohne Neustart (manuell verifiziert, beschrieben).
- [ ] Onboarding endet mit einer erfolgreich ausgeführten Hint-Aktion.
- [ ] 0 Hints → sichtbares, VoiceOver-angekündigtes Feedback.
- [ ] Kein `fatalError` im Produktcode (`grep -rn fatalError mouseless/` leer oder begründet).
- [ ] Keine deutschsprachigen UI-Strings ohne Lokalisierung.
