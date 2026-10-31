# 07 · Hint-Feedback & Type-ahead — P1

> read_when: Hint-Aktivierung, Lade-/Fehlerzustände, Eingabe während Scan, Browser-AX

## Problem

1. **Type-ahead geht verloren.** Während der Scan läuft, ist `matcher == nil`; `handleChar` liefert `false`, das Routing konsumiert
   die Taste trotzdem. Schnelle Nutzer (Aktivierung + Label in einem Fluss) verlieren Zeichen → falsches/kein Ziel.
2. **Kein Ladezustand, keine typisierten Fehler.** Langsame Apps (Xcode) zeigen nichts, bis der Snapshot kommt; Fehler/Timeout/0 Ziele
   enden alle in stillem Abbruch. (Altbefund UI-01/UI-07, offen.)
3. **`AXEnhancedUserInterface` wird gesetzt** (zusätzlich zu `AXManualAccessibility`), sobald Electron-Support an ist (Default an),
   einmal pro Prozess, nie zurückgesetzt. Bekannte Nebenwirkungen: Chromium-Apps langsamer/höhere CPU, Fensteranimationen und
   Window-Manager (Rectangle & Co.) verhalten sich anders. Für Nicht-Chromium-Apps überflüssig.
4. Kein Hint-Scan außerhalb der Frontmost-App: Menüleisten-Extras, Dock, Notification Center, Desktop-Icons nur via Grid.
5. `DispatchQueue.main.sync` in `HintModeController.deactivate` (unerreichbar bei MainActor-Isolation, aber Deadlock-Muster).

## Belege

- [EventTapManager+Routing.swift:161](../../mouseless/Core/EventTapManager+Routing.swift) — `routeHintMode` konsumiert immer
- [HintModeDelegate.swift:99](../../mouseless/HintMode/HintModeDelegate.swift) — `guard isActive, let matcher`
- [HintModeDelegate.swift:300](../../mouseless/HintMode/HintModeDelegate.swift) — stiller Abbruch bei 0 Zielen
- [HintModeDelegate.swift:224](../../mouseless/HintMode/HintModeDelegate.swift) — `DispatchQueue.main.sync`
- [SystemAccessibilityTransport.swift:66](../../mouseless/Accessibility/SystemAccessibilityTransport.swift) — `AXEnhancedUserInterface`

## Umsetzung (Leitplanken)

1. Eingabepuffer im Hint-Controller: Zeichen vor Commit sammeln, nach Commit in Reihenfolge anwenden; Puffer bei Cancel verwerfen.
2. Typisiertes Scan-Ergebnis `success/empty/timeout/cancelled/failure(permission|app)` bis in den Mode-State; sichtbarer
   Lade-Indikator nach ~120 ms (nicht sofort, kein Flackern); terminaler Zustand immer erreicht.
3. `AXEnhancedUserInterface` nur für bekannte Chromium-Prozesse ohne `AXManualAccessibility`-Support, nach Ende wieder zurücksetzen
   oder Option separat und default aus. Messung vorher/nachher (CPU der Ziel-App) dokumentieren.
4. Optional V1.1: Menüleisten-Extras/Dock als zusätzliche Scan-Scopes.
5. `DispatchQueue.main.sync`-Zweig entfernen.

## Akzeptanzkriterien

- [ ] Test: Aktivierung + 2 Zeichen vor Commit → korrektes Ziel ausgewählt.
- [ ] Test je Ergebnisfall → definierter UI-Zustand, kein hängendes „Scanning…“.
- [ ] Chromium-CPU nach Hint-Nutzung nicht dauerhaft erhöht (Messprotokoll in `docs/electron-accessibility.md`).
