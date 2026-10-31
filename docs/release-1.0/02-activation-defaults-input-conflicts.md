# 02 · Aktivierung, Defaults, Tastenkonflikte — P0

> read_when: Activation-Modifier, Default-Keymap, Command-Mode-Routing, Keybinding-UI

## Problem

1. **Hint/Grid/Scroll sind nach Neuinstallation nicht erreichbar.** Default-Keymap bindet nur Bewegung, Klick, Rechtsklick,
   Scroll und Action (`A`). Das Kernfeature Hint-Mode braucht erst einen Ausflug in die Settings.
2. **Default-Aktivierung = jedes gedrückte ⌥ (Superset-Match).** `matches()` prüft `(flags & mask) == mask`. Folge: jede
   Kombination, die ⌥ enthält, wird zum Command-Mode, gebundene Tasten werden geschluckt:
   - DE-Layout: `⌥E` = `€` → Rechtsklick. `⌥A` = `å` → Action-Palette. `⌥Space` (geschütztes Leerzeichen) → Klick.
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

- [ ] Frische Defaults: Hint, Grid, Scroll, Action ohne Settings erreichbar; Menüleiste zeigt sie korrekt (kein „?“).
- [ ] DE-Layout: `⌥E`, `⌥L`, `⌥5`, `⌥Space` tippen `€ @ [ ⍽` unverändert (bei Default-Aktivierung).
- [ ] US-Layout: Dead Keys `⌥E/⌥U/⌥I` funktionieren.
- [ ] `⌘⌥I` öffnet DevTools in Safari/Chrome.
- [ ] Rebind mit Konflikt fragt nach; Abbruch ändert nichts. Zweit-Keys bleiben erhalten.
- [ ] QWERTZ zeigt „Z“ für keyCode 0x10.

## Tests

Unit: Matrix `flags × activationSet → isCommandMode` (inkl. L/R). Routing-Tests in `EventTapManagerTests` für gekaperte
Kombinationen (müssen `.continueRouting`/passThrough liefern). Settings-Migration-Test (alte Daten + neue Defaults).
