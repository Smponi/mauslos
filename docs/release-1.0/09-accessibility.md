# 09 · Barrierefreiheit — P1

> read_when: Overlays, Settings-UI, Motorik-Ergonomie, VoiceOver, Systemeinstellungen für Bedienungshilfen

Mouseless richtet sich implizit an Menschen mit RSI, Tremor oder eingeschränkter Feinmotorik. Barrierefreiheit ist hier
Produktkern, nicht Kür.

## Problem

1. **Halten-Pflicht.** Command-Mode existiert nur, solange der Modifier gehalten wird. Für Sticky-Keys-Nutzer und bei
   eingeschränkter Kraft ungeeignet. Kein Latch-/Toggle-Modus. Interaktion mit macOS Sticky Keys ungetestet.
2. **Systempräferenzen ignoriert.** Keine Auswertung von Reduce Motion, Reduce Transparency, Increase Contrast,
   Differentiate Without Color. Eigener „Animations“-Toggle deckt nicht alles ab (UI-04 offen).
3. **Farbe trägt Bedeutung.** Grid mit Regenbogen-Tönung, Status-Punkt rot/grün, Liquid-Glass-Badges über beliebigem Inhalt (Kontrast variabel).
4. **VoiceOver.** Mode-Wechsel, Fehler, Ergebnisanzahl werden nicht angekündigt. Overlays sind für AT unsichtbar (ok), aber
   ohne Ersatzsignal.
5. **Settings.** Fenster fix 600×550, nicht resizable → bei großer Systemschrift abgeschnitten. Redundante `accessibilityLabel`
   auf Toggles mit identischem Text. Kleine `.caption`/`.secondary`-Texte.
6. **Koexistenz** mit Voice Control, Full Keyboard Access, Mouse Keys nicht dokumentiert/getestet.

## Belege

- [EventTapManager+Routing.swift:35](../../mouseless/Core/EventTapManager+Routing.swift) — Command-Mode nur bei gehaltenem Modifier
- ~~MenuBarView.swift:40 — Status nur Farbe~~ (behoben, siehe Stand)
- ~~SettingsView.swift:28 — fixe Fenstergröße~~ (behoben, siehe Stand)
- [GridOverlayView.swift](../../mouseless/GridMode/GridOverlayView.swift) — Regenbogen-Tints
- `grep -rn accessibilityDisplayShould mouseless/` → leer

## Umsetzung (Leitplanken)

1. Aktivierungsstil wählbar: Halten (Default) · Antippen = Latch bis Esc/Timeout · Doppeltippen. Sticky-Keys-Erkennung.
2. Zentrale `AccessibilityPreferences` (observable, reagiert auf `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`);
   alle Overlays lesen davon: Reduce Motion → keine Skalier-/Fade-Animationen; Reduce Transparency/Increase Contrast →
   opake Badges mit ≥ 4.5:1 Kontrast; Differentiate Without Color → Grid-Spalten zusätzlich über Label/Muster.
3. `NSAccessibility.post(element:notification: .announcementRequested, …)` für Mode an/aus, „12 Ziele“, Fehler.
4. Settings resizable, Dynamic-Type-taugliche Layouts, redundante Labels entfernen, Status mit Text + Symbol.
5. Kurze Doku „Mouseless mit Bedienungshilfen“: Voice Control, FKA, Mouse Keys, Sticky Keys.

## Akzeptanzkriterien

- [ ] Latch-Modus: komplette Hint-Aktion ohne gleichzeitig gedrückte Tasten möglich.
- [ ] Jede der vier Systempräferenzen ändert das Overlay-Verhalten sichtbar (Screenshots im PR).
- [ ] VoiceOver kündigt Mode-Wechsel und Fehler an (manuell).
- [ ] Accessibility Inspector Audit für Settings + Onboarding ohne Fehler.

## Stand Settings & Menüleiste (2026-11-07, [ADR 0012](../decisions/0012-settings-and-menu-bar-design.md))

Erledigt für die Settings-/Menüleisten-Punkte aus Problem 5 und Leitplanke 4 (Overlays, Latch, Systempräferenzen in
Overlays bleiben offen):

- [x] **Settings resizable**: `NSWindow` mit `.resizable`, Mindestgröße 640×440, Größe/Position/letzte Seite werden
  gemerkt (`SettingsWindowState`, `SettingsModelTests.testWindowStateRemembersSectionAndFrame`).
- [x] **Keine fixen Frames, die bei großer Schrift abschneiden**: Seiten sind `Form`s mit Systemschrift-Stilen in einer
  ScrollView; das Popover misst seine Höhe am Inhalt (`MenuBarPopoverIntegrationTests`).
- [x] **Redundante `accessibilityLabel`s entfernt**: Toggles/Slider tragen ihren sichtbaren Titel als Label; Slider
  melden ihren Wert (`accessibilityValue`: „220 ms“, „85 %“, „1250 Punkte pro Sekunde“).
- [x] **Status mit Text + Symbol**: `StatusLabel` (Symbol + Wort, Farbe nur unterstützend) im Popover und unter
  Allgemein; die Menüleisten-Symbole unterscheiden aktiv/pausiert/Problem (`MenuBarStatusTests`).
- [x] **Keine `.caption2`/`.caption` für Kerninfo** im Popover; Hilfetexte als System-Untertitel bzw. `.callout`.
- [x] **Tastatur**: Popover mit ↑/↓/Return/Space, ⌘, und ⌘Q; Settings vollständig über Tab/Pfeile (native
  Controls), Suche im Seitenleisten-Suchfeld; Fokusrückgabe an die vorherige App beim Schließen des Popovers.
- [x] **Reduce Motion** in den Settings: Pointer-Vorschau ohne Animation, Such-Sprung ohne Scroll-Animation.
- [ ] Accessibility-Inspector-Audit für Settings + Popover (manuell, nicht gelaufen).
- [ ] VoiceOver-Durchgang am echten Gerät (manuell).

