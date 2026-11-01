# Mouseless — Performance-, Effizienz- und Native-UI-Audit

> **Historisch (Stand 2026-08-15).** Offene Befunde wurden im [Senior-Review 2026-10-31](2026-10-31-senior-apple-review.html) nachgeprüft (Abschnitt Altbefunde) und in [docs/release-1.0/](../release-1.0/README.md) übernommen. Aktuelle Wahrheit: [ARCHITECTURE.md](../../ARCHITECTURE.md), [known-issues.md](../engineering/known-issues.md).

> `read_when`: V1-Core priorisieren, AX-/Runtime-Performance ändern, native UI-Qualität bewerten oder VIM für V2 planen.

**Stand:** 2026-08-15  
**Scope:** ausschließlich native macOS-App — Hint, Grid, Action, Scroll, Core-Runtime, Accessibility, Settings,
Build und Tests  
**Statuswerte:** `Implemented`, `Open · V1`, `Open · VIM/V2`

> **Scope-Entscheidung:** Die Landingpage ist verworfen und nicht bewertet. Frühere WEB-Befunde, Web-Bundle-Messungen,
> Prioritäten und Empfehlungen gehören nicht zu diesem Audit. Ein zukünftiger Neubau braucht ein separates Review.

## Kurzurteil

AX-01, ENE-02, ENE-01, CON-01 und CPU-01 sind umgesetzt: operation-spezifische AX-Attributprofile, event-driven
Secure-Focus, ein deterministischer Runtime-Lifecycle, ein MainActor-isolierter Grid-Layout-Cache und eine confined
Action-Suchpipeline reduzieren Materialisierung, Idle-Reads, Arbeit nach Disable, Grid-Race-/Key-Risiken und
MainActor-Arbeit. Der V1-Core ist Hint, Grid, Action, Scroll und die Runtime.

VIM ist ein experimentelles, standardmäßig deaktiviertes Opt-in. COR-01 bleibt ein bekanntes VIM/V2-Risiko und ist
vor V2-Produktionsfreigabe zwingend zu beheben; es bestimmt nicht die V1-Core-Reihenfolge. Der wichtigste nächste
V1-Core-Befund ist **AX-02**: Menüarbeit durch ein gemeinsames Node-/Depth-/Result-/Cycle-Budget hart begrenzen.

## 1. Neu berechnete Bestandszahlen

| Priorität | Open · V1 | Open · VIM/V2 | Implemented | Native gesamt |
|---|---:|---:|---:|---:|
| **P0 · kritisch** | 0 | 1 | 0 | 1 |
| **P1 · hoch** | 3 | 0 | 4 | 7 |
| **P2 · mittel** | 17 | 1 | 1 | 19 |
| **P3 · klein** | 17 | 1 | 0 | 18 |
| **Gesamt** | **37** | **3** | **5** | **45** |

Damit sind **40 native Befunde offen**: 37 im V1-Scope und 3 im experimentellen VIM/V2-Scope. Vier P1- und ein
P2-Befund sind umgesetzt. Diese Zahlen enthalten keine Landingpage-Befunde und keine Web-Bundle-Messung.

## 2. Priorisierte nächste Schritte

1. **AX-02 · P1 · Open · V1 — Menüarbeit hart budgetieren.** Nodes, Tiefe, Resultate und besuchte Identitäten über
   ein gemeinsames Budget begrenzen.
2. **UI-01 · P1 · Open · V1 — Scanfehler typisieren.** `success/cancelled/deadline/failure` bis zu den Mode-Zuständen
   transportieren; Loading garantiert beenden.
3. **ARC-01 · P1 · Open · V1 — Swift-6-Migration planen.** Bestehende Isolation-Schulden schrittweise schließen;
   Dokumentation nicht als Vollprojekt-Swift-6-Versprechen formulieren.
4. **AX-03 · P2 · Open · V1 — Target-Auflösung verschlanken.** Operation-spezifische Pläne sind vorhanden; Anzahl
   der Resolution-Schritte und deren Budgets als Nächstes messen/reduzieren.
5. **ENE-03 · P2 · Open · V1 — Cache-Refresh-Arbeit begrenzen.** Notification-lastige Apps messen und unnötige
   Invalidation-/Refresh-Kaskaden coalescen.

**Nicht in dieser Reihenfolge:** COR-01. Es bleibt P0 für die spätere VIM-Produktfreigabe, aber VIM ist für neue
Installationen aus, klar gewarnt und kein V1-Core-Modus.

## 3. Umgesetzte Befunde

### CPU-01 · P2 · Implemented — confined Action-Suche mit Latest-query-wins

`LatestActionSearchCoordinator` besitzt auf dem MainActor Daten-/Query-Generationen, Cancellation, Task-Identität und
das einzige UI-Commit-Gate. Ein injizierter `ActionSearchWorker` besitzt den vor-normalisierten, immutable Index auf
einem eigenen seriellen Executor; Normalisierung, Matching, Ranking und Highlight-Materialisierung verlassen damit den
MainActor. Query-Identität wird vor dem 30-ms-Debounce weitergeschaltet. Selbst nicht kooperativ abbrechende alte Arbeit
kann wegen Daten-/Query-/Task-Guard keinen UI-State überschreiben.

Score, Feldpräferenz und visueller Output bleiben erhalten; gleiche Scores brechen stabil nach ursprünglicher
Kandidatenposition. Leere Queries bleiben menu-first und innerhalb beider Gruppen stabil. Am Produktionslimit werden
bis zu 300 Kandidaten bewertet, aber höchstens 100 Treffer erhalten Highlight-Arrays und gelangen in die finale
Sortierung. Vorher wurden alle Treffer materialisiert und vollständig sortiert. Count-only Signposts messen pro Query
Kandidaten, Bewertungen, Matches, retained/materialized Top-k und Ranking-Vergleiche ohne Query- oder Elementinhalt.

Metal ist für diesen konkreten Workload verworfen: höchstens 300 kurze, variable Unicode-Werte, verzweigte
datenabhängige Vergleiche und stabile CPU-seitige Ordnung. Buffer-Encoding, Dispatch, Rücktransfer und
Highlight-Rekonstruktion würden feste Kosten und komplexere Cancellation hinzufügen; Instruments-Daten zu wesentlich
größeren oder dauerhaften Batches wären die Bedingung für eine Neubewertung.

**Evidenz:** `394b019e` (Owner-/Query-/Commit-/GPU-Design), `e515c3eb` und `d63b9ceb` (Ranking, Work-Bounds,
Executor-Isolation), `575b0490` (Worker/Top-k), `94a8d50e` (Latest-query-wins), `1f55f61b` (Controller/Signposts/
Regression), `b52e6936` (Architekturdokumentation), [`action-search-pipeline.md`](../action-search-pipeline.md).
Sieben neue deterministische Tests verwenden kontrollierte Continuations statt Sleeps.

### CON-01 · P1 · Implemented — atomarer Grid-Layout-Cache

`GridLayoutCache` besitzt Dictionary, Metrics, Get-or-insert und Invalidation explizit auf dem MainActor. Der
`GridLayoutCacheKey` enthält die exakte Punktgröße, Spalten und Zeilen und akzeptiert nur finite positive Größen sowie
die durch zehn Spaltenfarben/-keys und dreißig Zeilenlabels belegte Domäne. Ein Miss baut und inseriert synchron vor
der Rückgabe; ein Hit ist ein Dictionary-Lookup; Invalidation leert vor der Rückgabe. Der frühere Queue-Block,
unsynchronisierte Read/Write-Zugriff und verspätete Write sind entfernt. `GridOverlayWindow` erhält den Owner injiziert
und vergleicht den vollständigen Key; SwiftUI bekommt nur immutable Layout-Werte.

**Evidenz:** `bca36238` (Owner-/Key-/Ordering-Design), `bf6dfb6c` und `46bc277f` (RED-Tracer/typed Key),
`6da74f08` (atomarer Owner), `4dcfdb5f` (Domäne, Overlay-Seam und 11 Cache-Regressionen),
[`grid-layout-cache.md`](../grid-layout-cache.md). Belegte Work-Reduktion: pro vollem Key genau ein Build je
Cache-Generation statt potenziell mehrerer Builds vor asynchronen Inserts; keine CPU-/Energiebehauptung ohne
Instruments.

### AX-01 · P1 · Implemented — operation-spezifische AX-Attributprofile

`AXAttributePlan` wählt zentral Profile für Standard-/experimentelle Hint- und Action-Scans, Menü, Scroll, Focus und
beide Target-Resolution-Pfade. Der Transport führt weiterhin einen Batch pro Node aus; der Snapshot-Cache ist nach
Node plus Plan indiziert. Tests prüfen exakte Attributreihenfolge und Executor-Confinement.

| Operation | vorher | jetzt | belegte Reduktion |
|---|---:|---:|---:|
| Hint/Action standard | 19 | 12 | 7 / 36,8 % |
| Hint/Action experimentell | 19 | 14 | 5 / 26,3 % |
| Menü | 19 | 11 | 8 / 42,1 % |
| Scroll | 19 | 14 | 5 / 26,3 % |
| Focus role | 19 | 1 | 18 / 94,7 % |
| Target resolution | 19 | 5 | 14 / 73,7 % |

**Evidenz:** `48d35a1e` (Implementierung), `23dd3e57` (Tests), `bf783fbb` (Dokumentation),
[`accessibility-attribute-profiles.md`](../accessibility-attribute-profiles.md). Dies ist eine exakte Reduktion der
angeforderten Werte, keine unbelegte Latenzbehauptung.

### ENE-02 · P1 · Implemented — event-driven Secure Focus

`SecureFocusMonitor` besitzt AX-Fokusbeobachtung, PID-/Generation-Guard, Fail-closed Cache, Coalescing, bounded retry
und 30-Sekunden-Trust-Deadline. Eine stabile registrierte Session liest initial einmal statt alle 500 ms; ohne
Fokusereignis sind höchstens zwei Recovery-Reads pro Minute möglich. Stop/PID/Wake invalidiert synchron und drainiert
Observer-/Read-/Retry-/Watchdog-Arbeit.

**Evidenz:** `192d3612` (Implementierung), `3fbe61fd` (Energie-/Recovery-Tests), `f389a243` (Dokumentation),
[`secure-focus-monitoring.md`](../secure-focus-monitoring.md). Belegte Idle-Reduktion: von mindestens 120 Reads/min
auf einen Initial-Read plus maximal zwei Recovery-Reads/min in der beschriebenen stabilen Session.

### ENE-01 · P1 · Implemented — deterministischer Runtime-Lifecycle

`MouselessRuntime` ist alleiniger Owner von Input, Hint-Cache und Presentation. Start ist transaktional; Stop trennt
Quiesce vor dem ersten `await` von vollständigem Drain. Event Tap, Modi, delayed effects, VIM, Workspace-/AX-Observer,
Cache-Scans, Timer, Overlays und Drag-Cleanup folgen demselben Generation-/Ownership-Modell. `disabled` wird erst nach
Drain publiziert; Start-/Stop-Overlap ist serialisiert.

**Evidenz:** `7ad33d7f`, `e534329e`, `b7629e99` (Owner/Drain/Serialisierung), `ac39de2e` (Lifecycle-Tests),
`9b8bb210`, `cd749ea3` (Aktivierungs-/Teardown-Härtung und Docs),
[`runtime-lifecycle.md`](../runtime-lifecycle.md). Regressionen belegen Disable-Quiescence und frische Resource-Sets
nach Re-enable.

## 4. VIM/V2-Risiken

| ID | Prio | Status | Befund | Freigabebedingung |
|---|---|---|---|---|
| **COR-01** | P0 | Open · VIM/V2 | Delegate plus zurückgegebener Effekt können Click/Scroll/Drag doppelt ausführen. | Vor V2: ein Effektkanal, exakte Effect-count-Tests je Aktionsfamilie. |
| **EVT-01** | P2 | Open · VIM/V2 | Event-Routing prüft VIM-Konfiguration weiterhin pro Key-Event; Lifecycle-Änderungen sind jetzt zusätzlich event-driven. | Vor V2: reines Snapshot-Routing ohne Settings-Reconciliation im Tap. |
| **UI-11** | P3 | Open · VIM/V2 | Indicator-Screen-Fallback kann künstliche/offscreen Geometrie erzeugen. | Vor V2: fehlenden Screen sauber behandeln und Multi-monitor-QA. |

Die neue Produktpolicy ist eine Risikobegrenzung, keine Fehlerbehebung: frischer Default `false`, gespeichertes
explizites Opt-in bleibt erhalten, Settings warnen vor fehlender Produktionsreife und duplizierten Aktionen. Disabled
erzeugt keine VIM-Focus-/Recovery-/Workspace-/Wake-Ressourcen; Opt-in besitzt genau ein Set, Disable stoppt und drainiert
es. COR-01 selbst bleibt unverändert.

## 5. Offene V1-Befunde

### P1 — hoch

| ID | Status | Kurzbefund | Nächster Beleg/Fix |
|---|---|---|---|
| **AX-02** | Open · V1 | Menüscan besitzt Checkpoints/Deadline, aber kein gemeinsames Node-/Depth-/Result-/Cycle-Budget. | Budgetmodul und adversariale Menüfixtures. |
| **UI-01** | Open · V1 | Scanfehler erreichen Mode-State nicht zuverlässig; „Scanning…“ kann stehen bleiben. | Typisiertes Completion-Ergebnis, Retry/Cancel, terminaler Loading-State. |
| **ARC-01** | Open · V1 | Projekt kompiliert weiterhin in Swift 5; vollständige Swift-6-Isolation ist nicht aktiv. | Inkrementelle Migration mit Concurrency-Gates. |

### P2 — mittel

| ID | Status | Kurzbefund |
|---|---|---|
| **AX-03** | Open · V1 | Target-Auflösung kann mehrere serielle AX-Schritte benötigen; Profilbreite ist gelöst, Pfadlänge noch nicht. |
| **ENE-03** | Open · V1 | Notification-lastige Apps können Cache-Invalidierung und Refreshes treiben. |
| **ENE-04** | Open · V1 | Wiederholte Scroll-Validierungen können sich überlappen. |
| **MOV-01** | Open · V1 | Cursorbewegung cancelt/rescheduled Position-Cache-Arbeit bis zu 60-mal/s. |
| **MOV-02** | Open · V1 | Globale Settings werden wiederholt im 60-Hz-Bewegungspfad gelesen. |
| **MOV-03** | Open · V1 | Fester 16-ms-Timer ist nicht display-synchron; Energie/Smoothness-Policy ungemessen. |
| **LAT-01** | Open · V1 | Mehrere feste 50-ms-Verzögerungen liegen im Click-/Drag-Pfad. |
| **WIN-01** | Open · V1 | Hint-/Scroll-Overlay spannt ein Fenster über die Desktop-Union. |
| **WIN-02** | Open · V1 | Hint-/Action-Window-/Hosting-Strukturen werden pro Mode-Zyklus neu aufgebaut. |
| **UI-02** | Open · V1 | Debug-Overlay ist standardmäßig sichtbar. |
| **UI-03** | Open · V1 | Action-Suche sieht wie ein Textfeld aus, besitzt aber keine native Textfeld-/IME-/VoiceOver-Semantik. |
| **UI-04** | Open · V1 | Animations-Toggle deckt nicht alle Animationen/Systempräferenzen ab. |
| **UI-05** | Open · V1 | Action Rows sind Gestenflächen statt semantischer Controls. |
| **UI-06** | Open · V1 | Settings-Fenster ist starr und nicht resizable. |
| **UI-07** | Open · V1 | Fehler-/Leerzustände unterscheiden Ursache, Retry und Permission nicht. |
| **UI-08** | Open · V1 | Farbe/Glas tragen teils Bedeutung ohne vollständige Accessibility-Alternativen. |
| **BLD-01** | Open · V1 | Normaler lokaler Build kann an der lokalen Codesigning-Umgebung scheitern; unsigned ist der Diagnosepfad. |

### P3 — klein

| ID | Status | Kurzbefund |
|---|---|---|
| **CPU-02** | Open · V1 | Target-Deduplizierung ist O(n²). |
| **CPU-03** | Open · V1 | `Array(items.enumerated())` allokiert pro View-Body. |
| **CPU-04** | Open · V1 | `AnyView` erschwert SwiftUI-Diffing in Action Rows. |
| **CPU-05** | Open · V1 | Highlight-Text wird pro sichtbarer Row neu aufgebaut. |
| **CPU-06** | Open · V1 | Hint-Filter normalisiert Codes wiederholt beim Redraw. |
| **CPU-07** | Open · V1 | String-/`NSEvent`-Allokationen liegen im Zeichenpfad. |
| **AX-04** | Open · V1 | Browser-Attempt-Identitäten wachsen pro Prozesslebenszeit. |
| **GEO-01** | Open · V1 | Screen-Listen/Desktop-Union werden bei Overlay-Show mehrfach erzeugt. |
| **ENE-05** | Open · V1 | App-Aktivierungsarbeit braucht vollständige Handle-/Drain-Verifikation. |
| **EVT-02** | Open · V1 | Status-Callback bleibt auch bei deaktiviertem Debug-Overlay im Pfad. |
| **UI-09** | Open · V1 | Settings-Copy nennt nicht überall die tatsächliche Default-Scan-Tiefe. |
| **UI-10** | Open · V1 | Onboarding und Runtime-Permission-Fehler sind getrennte Flows. |
| **UI-12** | Open · V1 | Sichtbare Strings besitzen noch keine Lokalisierungsstruktur. |
| **UI-13** | Open · V1 | Kleine/transparente Hilfstexte bleiben ein Lesbarkeitsrisiko. |
| **BLD-02** | Open · V1 | Dependency-Buildskripte sind im nicht-interaktiven Build nicht robust dokumentiert. |
| **HYG-01** | Open · V1 | Xcode-Template-Code kompiliert ohne Produktfunktion mit. |
| **HYG-02** | Open · V1 | `default.profraw` liegt als Repository-Artefakt vor. |

## 6. Native UI-Entscheidung für VIM

Der Settings-Eingriff bleibt scope-fokussiert: native `Form`/`Section`/`GroupBox`, SF Symbol
`exclamationmark.triangle.fill`, semantisches Orange, sichtbare Hierarchie **Experimental → Not production-ready →
Risiko/V2-Plan**. Der Toggle heißt **Enable Experimental VIM Mode**. Nachgelagerte Einstellungen bleiben sichtbar,
sind aber deaktiviert. Accessibility-Label und -Hint transportieren Status/Risiko ohne Farbe. Es gibt keine modale
Bestätigung, keine neue Animation und keine eigene Transparenzfläche; Reduce Motion/Transparency werden daher nicht
umgangen.

## 7. Verifikation und Messgrenzen

| Gate | Ergebnis | Anmerkung |
|---|---|---|
| `swiftlint lint --strict` | **Bestanden** | Voller nativer Source-/Test-Scope, keine Warnungen. |
| `swiftformat . --lint` | **Bestanden** | Keine Formatabweichungen. |
| macOS Build/Test, normal signiert | **Umgebungsblock** | Build reproduzierbar bei `CodeSign mouseless.debug.dylib` mit `errSecInternalComponent`. Der separate Testversuch erreichte die signierten XCTest-Frameworks, materialisierte danach über 150 Sekunden keinen Test-Worker und wurde ohne Testausführung abgebrochen. Compiler/Linker waren erfolgreich. |
| macOS Build, Signing deaktiviert | **Bestanden** | Frisches DerivedData; gegenüber dem signierten Befehl ausschließlich `CODE_SIGNING_ALLOWED=NO`. |
| vollständige macOS Tests, Signing deaktiviert | **Bestanden** | Frisches DerivedData, ausschließlich `CODE_SIGNING_ALLOWED=NO`: 173 bestanden, 1 expliziter Real-Workload-Test ohne PID übersprungen, 0 fehlgeschlagen. Enthält 7 neue deterministische Action-Suchtests und bestehende Controller-/Overlay-Drain-Regressionen. |
| HTML Struktur/Responsive-Regeln | **Bestanden** | Standalone, keine externen Ressourcen, 45 konsistente IDs; Parser-, Tabellen- und schmale-Breite-Regeln statisch geprüft. |
| HTML Desktop-/Narrow-Render | **Nicht durchgeführt** | Struktur und Responsive-Regeln wurden statisch geprüft; kein visueller Renderbefund wird behauptet. |
| Landing Build/UI | **Nicht bewertet** | Verworfen; außerhalb dieses Audits. |

Statisch belegte Reduktionen sind oben ausdrücklich als Counts angegeben. CPU%, Energy Impact, Such-p50/p95,
AX-p50/p95,
WindowServer-Flächenkosten und 120-Hz-Frame-Pacing benötigen weiterhin reale Instruments-Traces. Keine solche
Messhypothese wird als erzielter Runtime-Gewinn ausgegeben.

## 8. Abschluss

Die fünf umgesetzten Pfade schließen priorisierte Idle-, Materialisierungs-, Lifecycle-, Grid-Cache- und
Action-Suchrisiken.
V1-Priorisierung kann sich jetzt auf bounded work konzentrieren. **Top next core step: AX-02.** VIM bleibt sichtbar im Code,
aber organisatorisch und technisch getrennt: default off, explizit gewarnt, ressourcenfrei wenn disabled und mit
COR-01 als zwingendem V2-Gate.
