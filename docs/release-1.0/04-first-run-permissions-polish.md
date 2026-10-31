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

- [x] Frischer Account: kein Debug-HUD sichtbar. — Default `false` + `SettingsMigration` v1 (`SettingsMigrationTests`).
- [ ] Icon in Finder, Accessibility-Liste, Onboarding, About sichtbar. — **Platzhalter** in allen Größen
  ([app-icon.md](../app-icon.md)); Onboarding/Menü verifiziert per Snapshot. Finder/TCC-Liste/About manuell prüfen;
  finales Icon-Design offen.
- [ ] Freigabe erteilen → Mouseless startet innerhalb von ≤ 2 s ohne Neustart. — Implementiert (`PermissionFlow`,
  1-s-Poll + AX-Notification, `PermissionFlowTests`). Manuelle Verifikation mit echter TCC-Freigabe steht aus (Agent
  darf Systemberechtigungen nicht ändern): frischer Build in `/Applications`, Guide offen lassen, in
  Systemeinstellungen einschalten → Häkchen „Zugriff erteilt“ erscheint, Menüleisten-Icon wechselt auf aktiv.
- [x] Onboarding endet mit einer erfolgreich ausgeführten Hint-Aktion. — Übungsschritt verlangt Klick auf „Click Me“,
  bestätigt über `.hintTargetSelected` (Maus-Klick wird erkannt und umgelenkt); „Überspringen“ bleibt möglich.
  Ende-zu-Ende mit echtem Event-Tap manuell prüfen (Self-Scan der eigenen App).
- [x] 0 Hints → sichtbares, VoiceOver-angekündigtes Feedback. — `FeedbackHUD` (+ Scan-Fehler), `HintModeFreshnessTests`.
- [x] Kein `fatalError` im Produktcode (`grep -rn fatalError mouseless/` leer).
- [x] Keine deutschsprachigen UI-Strings ohne Lokalisierung. — `Localizable.xcstrings` (en/de) für Setup, Menüleiste,
  HUD, Recorder; letzter deutscher Hardcode-String (Scroll-Settings) ersetzt. Übrige Settings-Strings sind englisch,
  aber noch nicht übersetzt (außerhalb dieses Pakets).

### Offen / bewusst nicht umgesetzt

- Leitplanke 6 (Cheat-Sheet bei langem Halten der Aktivierungstaste): nicht umgesetzt — berührt Routing/Timing
  (Paket 02/07). Ersatz: Cheat-Sheet im letzten Setup-Schritt + Key-Hints im Menü.
- Menüleisten-Statusvariante „Fehler“ nutzt `exclamationmark.triangle` (SF Symbol, Template), kein eigenes Asset.
- Exakter Modifier-Match / rechte ⌥ (Paket 02) unverändert; der Setup-Schritt empfiehlt stattdessen ⌃⌥ (bzw. ⌃⇧ mit
  VoiceOver) und erklärt den ⌥-Konflikt.
