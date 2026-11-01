# 02 · Aktivierung, Defaults, Tastenkonflikte — P0

> read_when: Activation-Modifier, Default-Keymap, Command-Mode-Routing, Keybinding-UI

**Status: umgesetzt** auf Branch `claude/activation-input-conflicts-be8145` (Entscheidung:
[ADR 0008](../decisions/0008-activation-model.md)). Offen: manuelle Verifikation unten. Abschnitte „Problem“ und
„Belege“ beschreiben den Stand vor der Umsetzung (`7c4466e`/`f97166d`).

## Problem

1. **Hint/Grid/Scroll sind nach Neuinstallation nicht erreichbar.** Default-Keymap bindet nur Bewegung, Klick, Rechtsklick,
   Scroll und Action (`A`). Das Kernfeature Hint-Mode braucht erst einen Ausflug in die Settings.
2. **Default-Aktivierung = jedes gedrückte ⌥ (Superset-Match).** `matches()` prüft `(flags & mask) == mask`. Folge: jede
   Kombination, die ⌥ enthält, wird zum Command-Mode, gebundene Tasten werden geschluckt:
   - DE-Layout: `⌥E` = `€` → Rechtsklick. `⌥A` = `å` → Action-Palette. `⌥Space` (geschütztes Leerzeichen) → Klick.
     (`⌥L` = `@` war entgegen früherer Notizen *nicht* betroffen: `L` ist per Default ungebunden.)
   - US-Layout: `⌥E`, `⌥U`, `⌥I` sind Dead Keys (´ ¨ ˆ) → Cursorbewegung statt Akzent.
   - `⌘⌥I` (DevTools in Safari/Chrome), `⌘⌥V` (Finder „Bewegen“), `⌘⌥B`, `⌘⌥Space` (Finder-Suche) werden gekapert.
3. **Keybinding-Rebind löscht stillschweigend.** `updateKeybinding` entfernt *alle* Keys der Aktion (Default hat Space **und** Q für Klick)
   und überschreibt eine andere Aktion auf derselben Taste ohne Warnung.
4. **Tastennamen hart US-QWERTY.** `keyCodeToString` liefert für keyCode `0x10` „Y“, auf QWERTZ steht dort „Z“.
   `SystemKeyboardLayout` existiert bereits, wird hier nicht genutzt. Menüleiste zeigt „?“ für ungebundenes Double-Click.

## Belege

- [UserSettings.swift:305](../../mouseless/Core/UserSettings.swift) — Default-Keymap (ohne hint/grid/scroll)
- [MouseAction.swift:133](../../mouseless/Core/MouseAction.swift) — `ActivationModifierSet.default = [.option]`
- [MouseAction.swift:177](../../mouseless/Core/MouseAction.swift) — Superset-`matches`
- [EventTapManager+Routing.swift:35](../../mouseless/Core/EventTapManager+Routing.swift) — `updateClassicMode`
- [UserSettings.swift:162](../../mouseless/Core/UserSettings.swift) — `updateKeybinding`
- [UserSettings.swift:350](../../mouseless/Core/UserSettings.swift) — `keyCodeToString`
- [MenuBarView.swift:67](../../mouseless/UI/MenuBarView.swift) — Double-Click-Hint ohne Binding

## Umsetzung (Leitplanken)

1. **Exakter Modifier-Match** als Default: nur die konfigurierten Modifier, keine zusätzlichen (⌘/⌃/⇧ gedrückt → kein Command-Mode).
   Optional Superset als Expertenoption.
2. **Links/Rechts unterscheiden** (device-dependent Flags `NX_DEVICERALTKEYMASK` etc.). Default-Vorschlag: **rechte ⌥** —
   auf DE/US kaum für Text genutzt, Daumen-erreichbar. Alternativ Hyper/Caps-Lock-Remap dokumentieren.
3. **Tap-vs-Hold-Erkennung:** Modifier allein kurz antippen (< ~200 ms, keine andere Taste) = Hint-Mode starten (Homerow-Muster);
   halten = Command-Mode. Damit ist Hint ohne Zusatz-Binding sofort erreichbar.
4. Default-Bindings ergänzen: `F` Hint, `G` Grid, `S` Scroll (oder vergleichbar), Drag-Varianten mit ⇧. Migration:
   bestehende User-Mappings nur ergänzen, wo Taste frei.
5. Keybinding-UI: Konflikt-Dialog („`E` ist ‚Rechtsklick‘ zugewiesen — ersetzen?“), mehrere Keys pro Aktion, „Auf Standard zurücksetzen“.
6. Alle Tastenlabels über `SystemKeyboardLayout` (UCKeyTranslate) für das aktive Layout; Reaktion auf Layoutwechsel.

## Akzeptanzkriterien

- [x] Frische Defaults: Hint, Grid, Scroll, Action ohne Settings erreichbar; Menüleiste zeigt sie korrekt (kein „?“).
  Beleg: `UserSettings.defaultKeyMapping` (F/G/S/A), Tap auf rechte ⌥ öffnet Hints ohne Binding
  (`EventTapActivationRoutingTests.testTapShowsHintsAndSecondTapHidesThem`), `MenuBarKeyHint.hints` zeigt nur
  gebundene Aktionen (`MenuBarStatusTests`), `keyLabel(for:)` mit „?“-Fallback entfernt.
- [x] DE-Layout: `⌥E`, `⌥L`, `⌥5`, `⌥Space` tippen `€ @ [ ⍽` unverändert (bei Default-Aktivierung = rechte ⌥; mit
  der linken ⌥). Beleg: `testLeftOptionKeepsTypingCharactersAndDeadKeys`; Layout-Übersetzung
  `KeyBindingEditingTests.testLayoutTranslationWithModifiers` (German: € @ [ U+00A0).
- [x] US-Layout: Dead Keys `⌥E/⌥U/⌥I` funktionieren (linke ⌥). Beleg: wie oben (Routing passiert) +
  `testLayoutTranslationWithModifiers` (US: `.deadKey`).
- [x] `⌘⌥I` öffnet DevTools in Safari/Chrome — Event wird durchgereicht, auch mit rechter ⌥ und mit „beide ⌥“.
  Beleg: `testCommandOptionShortcutsPassUnderExactMatch` (`⌘⌥I/V/Space`), `testCommandAfterEntryLeavesLayerAndStopsMotion`.
- [x] Rebind mit Konflikt fragt nach; Abbruch ändert nichts. Zweit-Keys bleiben erhalten. Beleg: `KeyRecorder`
  (`confirmationDialog`, „Replace“/„Cancel“), `KeyMapEditor` + `KeyBindingEditingTests` (Multi-Key, Konflikt,
  Ersetzen nur dieser Taste, Reset pro Aktion inkl. Konfliktliste, global).
- [x] QWERTZ zeigt „Z“ für keyCode 0x10. Beleg: `testLabelsFollowInjectedLayout` (installiertes
  `com.apple.keylayout.German`), Live-Wechsel über `KeyboardLayoutMonitor`.

Zusätzlich aus dem Zielbild:

- [x] Exakter Match als Default, Superset als Expertenoption; Entry- und In-Layer-Regel getrennt (⇧ toleriert,
  ⌘/⌃ beendet sauber). Beleg: `ActivationModifierSetTests` (Matrix inkl. L/R, Fn, Caps Lock, Numpad, synthetisch).
- [x] Links/rechts über `NX_DEVICE*`-Bits (gegen `IOLLEvent.h` des macOS-26-SDK geprüft), Codable mit
  Rückwärtskompatibilität (`testCodableDecodesPreSideDataAsEitherSide`).
- [x] Tap-vs-Hold als reine State-Machine mit injizierter Uhr; Abbruch durch Taste, Repeat, zweiten Modifier,
  Mausklick, Scroll, Tap-Re-Enable, Secure Input. Beleg: `ActivationGestureDetectorTests`,
  `testTapIsCancelledByOtherInput`, `testTapIgnoredUnderSecureInputOrWhenDisabled`.
- [x] Keine verwaisten keyUps. Beleg: `testKeyUpAndRepeatsAfterModifierReleaseAreConsumed`,
  `testKeyUpAfterModeChangeIsConsumed`, `testKeyUpOfPressTheAppSawPassesThrough`, `testLostKeyUpHealsOnNextPress`.
- [x] Warnung bei Layout-Zeichen/Dead Key/bekanntem Kürzel (nur bei Aktivierung „beide Seiten“). Beleg:
  `KeyBindingAdvisor`, `testEitherSideOptionWarnsAboutCharactersAndDeadKeys`, `testKnownShortcutsWarn`.
- [x] Migration v2 + einmaliger nicht-modaler Hinweis (HUD + Menüleisten-Karte, en/de). Beleg:
  `SettingsMigrationTests` (v2-Fälle), `ActivationChangeNoticeView`.
- [x] Onboarding: Empfehlung rechte ⌥ + Tap, VoiceOver-Variante (⌃⌥-Preset ausgeblendet), Live-Tastencheck,
  Fallback ohne rechte ⌥; Übungsschritt per Tap. Beleg: `OnboardingModelTests`.
- [x] VIM unverändert (Routing davor/danach; VIM-Tests grün).

## Tests

Unit: Matrix `flags × activationSet × policy → entry/stay` (`ActivationModifierSetTests`), State-Machine
(`ActivationGestureDetectorTests`), Routing (`EventTapActivationRoutingTests`), Keymap/Layout/Warnungen
(`KeyBindingEditingTests`), Migration v1→v2 (`SettingsMigrationTests`), Onboarding-Presets/Probe
(`OnboardingModelTests`).

## Manuelle Verifikation (vor Merge, Build aus diesem Branch in `/Applications`)

Vorher: Accessibility-Freigabe neu setzen (ad-hoc-Signatur, ADR 0004).

**DE-Layout (Deutsch – QWERTZ)**
- [ ] Linke ⌥ + `E` / `L` / `5` / `Space` in TextEdit → `€ @ [` und geschütztes Leerzeichen.
- [ ] Rechte ⌥ halten + `Z`(Pos. Y)/`U`/`I`/`O` bewegt den Zeiger; Loslassen stoppt sofort, kein „u“ getippt.
- [ ] Rechte ⌥ kurz antippen → Hints; erneut antippen → weg. Lange halten ohne Taste → nichts.
- [ ] Settings → Controls und Menüleiste zeigen `Z` statt `Y`; Eingabequelle auf US wechseln → Labels wechseln live.

**US-Layout (ABC/U.S.)**
- [ ] Linke ⌥ + `E` dann `e` → `é`; `⌥U` `u` → `ü`; `⌥I` `i` → `î`.

**Systemkürzel / Apps**
- [ ] Safari und Chrome: `⌘⌥I` öffnet DevTools (mit linker *und* rechter ⌥).
- [ ] Finder: `⌘C` auf Datei, `⌘⌥V` bewegt sie. `⌘⌥Space` öffnet Finder-Suche.
- [ ] Rectangle installiert, Default-Kürzel: `⌃⌥←/→`, `⌃⌥Return`, `⌃⌥F`, `⌃⌥E` funktionieren mit rechter-⌥-Aktivierung.
- [ ] Zoom (Bedienungshilfen): `⌥⌘8`, `⌥⌘=`, `⌥⌘-`.
- [ ] Passwortfeld (Safari-Login): rechte ⌥ antippen öffnet **keine** Hints.

**VoiceOver an**
- [ ] Setup-Guide: Empfehlung rechte ⌥, ⌃⌥ nicht als Preset; VO-Befehle (`⌃⌥→`, `⌃⌥Space`) unverändert.
- [ ] Tap auf rechte ⌥ zeigt Hints; Feedback wird angesagt.

**Upgrade**
- [ ] Profil mit altem `activationModifierFlags = 524288` (⌥): nach Start rechte ⌥, Launch-HUD einmalig,
  Menüleisten-Karte bis „Verstanden“.
- [ ] Profil mit ⌃⌥: bleibt ⌃⌥, Hinweis „exakt“.

Hinweis: Testläufe teilen die Prefs-Domain `com.phil.mouseless` (AGENTS.md) und führen Migration v2 dort aus.
