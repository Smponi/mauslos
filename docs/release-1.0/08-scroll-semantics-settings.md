# 08 · Scroll-Semantik & Settings-Copy — P1

> read_when: Scroll-Aktionen, Scroll-Mode-Keys, Settings-Labels

## Problem

Die Vorzeichen-Konvention ist intern widersprüchlich und wird in der UI durch **vertauschte Labels** kaschiert:

- Scroll-Mode: `k` → `dy +1`, `u`-Burst `+500`, `gg` `+50.000` ⇒ **positiv = nach oben** (CG-Konvention).
- Aktionen: `.scrollUp` → `dy −1` ⇒ scrollt **nach unten**.
- Settings: `KeyRecorder(action: .scrollDown, label: "Scroll Up")` und umgekehrt, plus deutscher Hilfetext
  „Scroll Up = Scrollbar nach oben (Inhalt nach unten)“.
- README/MenuBar/`MouseAction.label` sagen „B = Scroll Up“. Was passiert tatsächlich? Hängt davon ab, welche Stelle man liest.

Zusätzlich: VIM nutzt dieselbe invertierte Konvention (`.scrollUp → dy −1`). Scroll-Bursts sind Pixel-Magiezahlen (500, 50.000),
statt seitenbezogen (Viewport-Höhe aus AX-Frame des Scroll-Ziels).

## Belege

- [EventTapManager+Routing.swift:364](../../mouseless/Core/EventTapManager+Routing.swift) — `.scrollUp → dy −1`
- [EventTapManager+Routing.swift:379](../../mouseless/Core/EventTapManager+Routing.swift) — `0x26 (j) → dy −1`, `0x28 (k) → +1`
- [ScrollSettingsView.swift:13](../../mouseless/UI/ScrollSettingsView.swift) — vertauschte Labels
- [ScrollSettingsView.swift:19](../../mouseless/UI/ScrollSettingsView.swift) — deutscher Hilfetext
- [docs/scroll-mode.md](../scroll-mode.md) — „natural-scroll signs are intentionally inverted“

## Umsetzung (Leitplanken)

1. Eine semantische Richtung im Domain-Modell: `ScrollDirection.contentUp/Down/Left/Right` (= was der Nutzer sieht).
   Genau **eine** Stelle übersetzt in CG-Wheel-Deltas. Natural-Scrolling-Einstellung nicht berücksichtigen (synthetische
   Events sind davon unabhängig) — per manuellem Test bestätigen und dokumentieren.
2. Labels = Aktion. Migration: gespeicherte Keymaps, die heute „scrollUp“ auf die Taste mappen, die der Nutzer als „Scroll Down“
   kennt, so umschreiben, dass das **wahrgenommene Verhalten** gleich bleibt.
3. Half-page/Top/Bottom über Viewport-Höhe oder AX-Scroll-Actions (`AXScrollDownByPage`) wo verfügbar.
4. Settings-Copy englisch + lokalisiert.

## Akzeptanzkriterien

- [ ] Test: jede Aktion/Taste → erwartete CG-Delta-Vorzeichen (eine Tabelle, ein Test).
- [ ] Manuell Safari/Finder/Xcode: „Scroll Up“ zeigt weiter oben liegenden Inhalt — mit Natural Scrolling an **und** aus.
- [ ] Keine vertauschten Labels; Migrationstest grün.
