# 06 · Event-Tap-Threading & Mausereignisse — P1

> read_when: CGEventTap, Tastatur-/Mauslatenz systemweit, Tap-Timeouts, Hint-Preparation-Invalidierung

## Problem

1. **Aktiver Tap auf dem Main-Thread.** Der `.defaultTap` (Filter, nicht listen-only) hängt am Main-Run-Loop. Jede Taste
   **systemweit** wartet, bis Mouseless’ Main-Thread frei ist. Main macht parallel SwiftUI-Layout, Overlay-Rendering, AX-Commits.
   Gemessen: Hint-Hosting-Aufbau bis ~75 ms (300 Hints, Audit 2026-09-05). In dieser Zeit stockt Tippen in **allen** Apps.
2. **Mausereignisse im aktiven Tap.** `scrollWheel`, `leftMouseDown/Up/Dragged`, `rightMouseDown`, `otherMouseDown` laufen durch
   denselben Filter-Tap — nur um `hintController.invalidatePreparation()` aufzurufen. Trackpad-Scroll (bis 120 Ereignisse/s) und Drags
   werden damit an Mouseless’ Main-Thread gekoppelt.
3. **Invalidierung pro Ereignis.** Jedes Scroll-/Drag-Ereignis: Epoch++, Task cancel, Ticket verwerfen, neuer `Task.sleep(200 ms)`.
   Während des Scrollens nie fertig vorbereitet; ständige Task-Allokation. (Verwandt: ENE-03.)
4. `tapDisabledByUserInput` wird wie Timeout behandelt und sofort re-enabled. Sollte geloggt und differenziert werden.

## Belege

- [EventTapManager.swift:158](../../mouseless/Core/EventTapManager.swift) — `tapCreate(.cgSessionEventTap, .headInsertEventTap, .defaultTap)`
- [EventTapManager.swift:156](../../mouseless/Core/EventTapManager.swift) — Maus-Masken
- [EventTapManager+Routing.swift:17](../../mouseless/Core/EventTapManager+Routing.swift) — Invalidierung pro Mausereignis
- [EventTapManager+Routing.swift:51](../../mouseless/Core/EventTapManager+Routing.swift) — Re-Enable-Logik
- [HintPreparationController.swift:35](../../mouseless/HintMode/HintPreparationController.swift) — 200-ms-Debounce

## Umsetzung (Leitplanken)

1. Tastatur-Tap auf **dedizierten Thread** mit eigenem CFRunLoop (QoS userInteractive). Routing-Entscheidung muss dort synchron,
   allokationsarm und lock-kurz sein (State-Machine als Value + `Mutex`/Atomics). UI-/AX-Effekte per Hop auf MainActor.
   Entscheidung „consume/pass“ darf nie auf Main warten.
2. Mausereignisse in **separaten `.listenOnly`-Tap** (oder ganz entfernen und auf AX-Notifications + Scroll-Ende-Heuristik setzen).
3. Invalidierung coalescen: Dirty-Flag + ein Timer; neu planen erst nach Ruhephase (z. B. 250 ms nach letztem Scroll-Event).
4. Instrumentierung: os_signpost für „Tap-Callback-Dauer“, Ziel p99 < 1 ms; Warnlog bei > 5 ms.

## Akzeptanzkriterien

- [ ] Während Hint-Overlay-Aufbau keine messbare Tippverzögerung in einer anderen App (Signpost-Messung dokumentiert).
- [ ] Mausereignisse nicht mehr im Filter-Tap.
- [ ] Unit-Test: 1.000 Scroll-Events → höchstens 1 geplante Preparation.
- [ ] Swift-Concurrency korrekt (kein `assumeIsolated` auf Nicht-Main-Thread; Tests unter TSan grün).

## Risiken

Thread-Wechsel ändert Isolation des `EventTapManager` (heute default MainActor). Schrittweise: zuerst reine Routing-Entscheidung
extrahieren (pure, testbar), dann Thread umziehen. Paket 10 (Swift 6) profitiert.
