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

- [x] Entscheidung wartet nie auf Main: `EventTapThreadTests.testKeyboardDecisionNeverWaitsForMain`; Messung (Main in
  100-ms-Scheiben blockiert) p99 0,009 ms statt ≈ 95 ms — [input-pipeline.md](../engineering/input-pipeline.md).
  Reale Signpost-Messung in einer anderen App: offen (manuell, Anleitung dort).
- [x] Mausereignisse nicht mehr im Filter-Tap (`SystemEventTapFactory.mouseMask`, `.listenOnly`).
- [x] Unit-Test: 1.000 Scroll-Events → 1 Revocation, 1 Timer, 1 Preparation (`EventTapManagerTests`,
  `HintPreparationLifecycleTests.testThousandInvalidationsAndScrollEventsScheduleOnePreparation`).
- [x] Swift-Concurrency: `assumeIsolated` nur im main-gehosteten Pfad (VIM); `bin/gate tsan` grün (418 Tests, 0 Reports).

Status: umgesetzt ([ADR 0011](../decisions/0011-event-tap-thread.md)), Branch `claude/event-tap-threading-dfaa9d`.

## Manuelle Checkliste (offen, braucht Hardware + Freigabe; ad-hoc-Signatur: nach jedem Build neu freigeben)

- [ ] Tippen in TextEdit, während Settings, Setup-Guide und Action-Panel offen sind und Hints aufgebaut werden.
- [ ] Trackpad-Scroll in Safari mit laufender Mouseless; Drag zwischen Monitoren.
- [ ] Tap-to-Hint mit Klick dazwischen (keine Hints) und Hint-Drag (bricht nicht mehr selbst ab).
- [ ] Sleep/Wake; Accessibility entziehen und wieder geben; VIM an/aus während Mouseless läuft.

## Risiken

Thread-Wechsel ändert Isolation des `EventTapManager` (heute default MainActor). Schrittweise: zuerst reine Routing-Entscheidung
extrahieren (pure, testbar), dann Thread umziehen. Paket 10 (Swift 6) profitiert.
