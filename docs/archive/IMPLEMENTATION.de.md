# Implementierungsdetails

> **Archived (historical, 2026-11-01):** superseded by [ARCHITECTURE.md](../../ARCHITECTURE.md) (English, verified against `f284bae`). Mentions `HintCacheManager` (30 s TTL), which no longer exists — today: `HintPreparationController`.

> read_when: Event-Tap, Accessibility-Scanner, Target-Aktionen, Overlays, Grid Mode oder experimentellen VIM-Lifecycle ändern

## 1. Event Tap

`EventTapManager` nutzt einen `CGEventTap` am Session-Event-Stream. Der Callback filtert Keyboard-Ereignisse,
routet den aktuellen Modus und entscheidet, ob das Ereignis ans System weitergeht.

Harte Invariante: Der Event-Tap macht keine Accessibility-Aufrufe und wartet nicht auf Scanner-Arbeit.
`VIMModeController.checkSecureFieldFocus()` liest ausschließlich einen maximal eine Sekunde alten MainActor-Cache.
Unbekannter oder abgelaufener Zustand fällt sicher auf Insert Mode zurück. Die Aktualisierung läuft asynchron über
den gemeinsamen Accessibility-Executor.

Blocking-Arbeit im Callback gefährdet den globalen Input. Neue IO-, AX-, Lock- oder Main-Thread-Hops gehören nicht
in diesen Pfad.

### Interaction Session

`InteractionSession` besitzt als einziges MainActor-Modul Drag-State und Reihenfolge. Hint/Grid liefern ausschließlich
Movement-, Selection- oder Cancel-Intent. `SystemDragEventPoster` ist zustandslos; `MouseController` besitzt keinen
Drag-Bool und kein Toggle-Lifecycle-Interface mehr.

Die Sequenz ist `leftMouseDown`, null bis viele `leftMouseDragged`, exakt ein `leftMouseUp`. Wiederholte Begin-/End-/
Cleanup-Aufrufe sind No-ops. Disable, Tap-Failure/-Invalidierung, Permission-Revoke, Sleep, Termination, Mode-Wechsel und
Owner-Deinit laufen über denselben Cleanup-Pfad. Details: [Interaction session lifecycle](../interaction-lifecycle.md).

## 2. Accessibility-Modul

### Request

Hint, Action und Scroll erfassen die Vordergrund-App jeweils einmal über `WorkspaceApplicationProviding`.
`ScanRequestFactory` baut daraus einen unveränderlichen Request mit:

- PID und optionaler Bundle-ID;
- Display-Frames im AX-Koordinatensystem;
- Scope, Tiefe, Ergebnislimit und Feature-Konfiguration;
- Generation;
- monotoner Deadline.

Der Scanner fragt `NSWorkspace.frontmostApplication` nicht selbst ab.

### Executor

`AccessibilityScanner` ist ein Actor mit einem eigenen `DispatchSerialQueue`-Executor. Der produktive
`AccessibilityRuntime` injiziert dieselbe Queue in Scanner und `SystemAccessibilityObserver`. Alle synchronen
AX-Aufrufe und alle Live-Handles bleiben dort.

Warum seriell: AX ist synchrones Cross-Process-IPC; Ziel-Apps bearbeiten UI-nahe AX-Arbeit häufig selbst seriell.
Lokale Subtree-Parallelität würde Ownership, Cancellation und Ziel-App-Contention verschärfen, ohne belegten
Durchsatzgewinn. Eine Änderung braucht reale Instruments-Traces.

### Transport und Batch

`SystemAccessibilityTransport` kapselt die System-API. `SystemAXNode` hält ein retained
`Unmanaged<AXUIElement>`, ist absichtlich nicht Sendable und verlässt den Actor nie.

`AXUIElementCopyMultipleAttributeValues` liefert pro besuchtem Node weiterhin genau einen Batch-Snapshot, dessen
`AXAttributePlan` aber nur die für die aktuelle Operation nötigen Werte anfordert. Traversal wird mit Hint-, Action-,
optional experimentellen oder Scroll-Feldern komponiert; Menu, Focus und Target-Resolution besitzen eigene Pläne.
Die Batch-Größe sinkt damit von fix 19 auf 1–14 Attribute. Der Snapshot-Cache ist nach Node und Plan indiziert;
Action-Namen werden weiterhin nur bei Bedarf gelesen und separat im Scan-State gecacht. Exakte Matrix:
[Accessibility attribute profiles](../accessibility-attribute-profiles.md).

### Traversal

- Cancellation/Deadline-Checkpoint vor jedem Node und Menü-Schritt.
- Cycle-Schutz über actor-confined Node-Identität.
- Nichtleere `AXVisibleChildren` vor `AXChildren`.
- Kein willkürliches First-50-Prefix.
- Frameless Container werden weiter traversiert.
- Leaf-Rollen stoppen Rekursion.
- WebArea setzt effektive Web-Tiefe zurück; Wrapper zählen nur innerhalb Web-Content speziell.
- Positionierte Ergebnisse müssen einen erfassten Display-Frame schneiden.
- Hint/Action maximal 300, Scroll maximal 50 Ergebnisse.

### Value-only Seam

`ScanSnapshot` und `TargetSnapshot` sind Sendable Value-Daten. Mode, Overlay und Cache besitzen kein
`AXUIElement`, `Unmanaged` oder anderes Live-Target. `LatestScanCoordinator` erlaubt einen Commit nur, wenn PID,
Generation, Task-Zustand und Resultat weiterhin zusammenpassen.

Cancellation kann einen bereits laufenden synchronen System-Call nicht präemptieren. Sie beendet den Scan am
nächsten Checkpoint und verhindert in jedem Fall den State-Commit.

### Target-Aktionen

Ein Snapshot ist keine Action-Capability. Unmittelbar vor Klick, Drag, Menüaktion oder Scroll-Auswahl:

1. frisches Application-Element für die Snapshot-PID erzeugen;
2. Screen-Target per Hit-Test/Parent-Walk oder Menü per Breadcrumb auflösen;
3. Rolle, optionalen Identifier und erwarteten Frame validieren;
4. aktuelle Geometrie zurückgeben oder AX-Aktion ausführen;
5. bei Abweichung `staleTarget` liefern.

## 3. Mode-Flows

### Hint

`HintCacheManager` hält PID-gebundene Value-Projektionen mit 30 Sekunden TTL. AX-Notifications invalidieren mit
500 ms Debounce. Cache-Hit rendert sofort und startet Refresh; die Auswahl wird trotzdem live validiert.

### Action

Der gemeinsame `.actions`-Scan enthält klickbare Targets und optional die Menü-Hierarchie. `ActionScanner` ist nur
ein Value-Mapper. `ActionSearchWorker` indexiert gecachte Character-Arrays auf einem eigenen seriellen Executor;
`LatestActionSearchCoordinator` committed nur die aktuelle Daten-/Query-Generation. Die Aktion wird live aufgelöst.

### Scroll

`.scrollAreas` erkennt Rollen, Scrollbars, Actions und Web-Fallbacks. Ein ausgewähltes Target durchläuft zuerst den
`validating`-Zustand. `scrollTargetPoint` wird erst nach erfolgreicher Live-Validierung publiziert und danach alle
zwei Sekunden erneuert.

### Grid

Grid Mode nutzt nur Bildschirmgeometrie und keine Accessibility:

```swift
enum GridModeState {
    case selectingColumn
    case selectingCell(column: Int)
    case cellSelected(column: Int, row: Int)
}
```

Die Liquid-Glass-UI liegt in `GridOverlayView`.
Grid publiziert für Center- und Subcell-Aktionen denselben Positions-Intent; `EventTapManager` entscheidet anhand der
Interaction Session zwischen normalem Click und Drag-Abschluss.

### VIM (experimentell / V2)

VIM gehört nicht zum V1-Core und ist für neue Installationen standardmäßig deaktiviert. `UserSettings` liest und
schreibt die bestehende `vimModeConfigData`-Präferenz über einen kleinen Persistenz-Seam; ein vorhandenes explizites
Opt-in bleibt erhalten, ein fehlender oder ungültiger Wert fällt auf `VIMModeConfig.default` mit `enabled == false`.

`EventTapManager` erzeugt `VIMModeController` ausschließlich lazy bei aktivem Opt-in und laufendem Input. Disable
entfernt Workspace-/Wake-Observer, stoppt `SecureFocusMonitor`, invalidiert Leader-Timer und drainiert die abgelösten
Tasks über `MouselessRuntime.settingsDidChange()`. Bei deaktiviertem VIM existiert keine VIM-Hintergrundarbeit.

COR-01 (doppelte Aktionen durch Delegate plus Rückgabeeffekt) bleibt bewusst offen. Der deutlich gewarnte Opt-in macht
ihn zu einem VIM/V2-Risiko, nicht zum nächsten V1-Core-Schritt; vor einer V2-Produktionsfreigabe ist er zwingend zu
beheben.

## 4. Koordinaten und Overlays

AX-Frames verwenden globale Screen-Koordinaten. `DesktopSnapshot` erfasst alle Displays; Tests sichern negative
X-Koordinaten und Multi-Monitor-Filterung. Overlays projizieren diese Werte in ihre AppKit/SwiftUI-Hosts.
Klick-/Drag-Punkte kommen aus dem frisch validierten Frame.

## 5. Observability

`AccessibilityScanInstrumentation` erzeugt Points-of-Interest für Scan-Dauer, erstes brauchbares Resultat,
Cancellation und Stale-Discard. Logger-Felder enthalten nur Dauer und Counts: visited nodes, AX calls, batch calls,
requested attributes, results.

Keine Labels, getippten Zeichen, Menüpfade, Identifier oder Koordinaten loggen.

Messablauf, opt-in Real-Workload-Harness und vorläufige Budgets:
[Accessibility scanning](../accessibility-scanning.md).

## 6. Permissions und Swift-Modus

App Sandbox bleibt für Cross-Process-AX deaktiviert. Accessibility und Input Monitoring sind getrennte TCC-Rechte.
Secure Input kann den Event-Tap systemseitig deaktivieren.

Das Accessibility-Modul ist Swift-6-strict-konzipiert und nutzt keinen neuen `@unchecked Sendable` Escape Hatch.
Das Gesamtprojekt baut weiterhin in Swift 5 mit Default MainActor; bestehende Swift-6-Schulden liegen unter anderem
in `Core/AccessibilityManager.swift` und einzelnen Tests.
