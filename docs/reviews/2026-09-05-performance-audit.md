# Mouseless: Performance, Effizienz und sichere Ziele

> **Historisch (Produktcode `e792318`, Nachträge 2026-09-06/07).** Mehrere Befunde sind seitdem behoben (Renderer, sichtbare Kinder, Ziel-Identität, Action-Streaming). Aktuelle Wahrheit: [accessibility-scanning.md](../accessibility-scanning.md), [hint-preparation-and-action-streaming.md](../hint-preparation-and-action-streaming.md), [known-issues.md](../engineering/known-issues.md).

> read_when: planning V1 performance work, changing Hint/Action scanning or caching, measuring 120 Hz responsiveness

Stand: 2026-09-05, Produktcode `e792318`. Native macOS-App; VIM und Landingpage außerhalb des Audits.
Bewertung anhand der aufgerufenen Swift-Implementierung. Ältere Architekturtexte dienen nicht als Beleg.
Zum Audit-Zeitpunkt blieb das Produktverhalten unverändert; ergänzt wurden opt-in Messungen und ein reproduzierbarer Identitätsfehler.

Nachtrag 2026-09-06: Der gemeinsame Hint-/Action-Renderer wurde anschließend optimiert.
[Implementierung, A/B-Messungen und offene Rendergrenzen](../hint-rendering.md). Die folgenden Codezeilen
und Befunde beschreiben den ursprünglichen Stand `e792318`.
Ein weiterer [AX-Nachtrag](../ax-visible-traversal.md) behebt die Verwechslung leerer/fehlender sichtbarer Kinder und
reduziert ungenutzte Handle-Erzeugung. Die übrigen AX- und Timer-Befunde bleiben offen.

## Entscheidung

Die App hat mehrere voneinander unabhängige Latenzquellen. Die besten Ansatzpunkte sind:

1. Bewegung/Scrollen an den Display-Takt koppeln und Geschwindigkeit zeitbasiert berechnen.
2. Hint-Fenster und View-Baum wiederverwenden. Den Renderer danach gezielt vereinfachen.
3. Action-Daten stufenweise bereitstellen: Menüindex und sichtbare Ziele getrennt behandeln.
4. AX-Arbeit nach tatsächlicher Sichtbarkeit, Payload, Zeit und Knotenbudget begrenzen.
5. Cache über Zielidentität und Frische der Geometrie absichern; alte Bildschirmkoordinaten bleiben keine Autorität.

Die vorhandenen Actor-Grenzen und Latest-Wins-Koordinatoren sind eine gute Grundlage. Ein kompletter Rewrite,
Metal-Fuzzy-Matching oder unbeschränkt parallele AX-Scans wären momentan schlecht begründete Investitionen.

## Gemessene Millisekunden und Grenzen

Apple M1 Pro, 16 GiB RAM, macOS 26.6.2, Xcode 26.6. Ein 1512 × 982-Punkte-Display meldet maximal 120 Hz.
Release `-O`, `ENABLE_TESTABILITY=YES`, Code-Coverage aus, keine parallelen XCTest-Runner.
20 Samples nach einem verworfenen Warm-up je Kombination. p50: oberer mittlerer Messwert; p95: nearest rank.
Der Test-Host enthält weiterhin XCTest und dessen Diagnostik. Keine Behauptung einer unverfälschten Store-Binary-Messung.
Die numerischen Einzelwerte stehen in [performance-metrics.json](2026-09-05-performance-metrics.json).

| Tatsächlich ausgeführter Code | Last | p50 | p95 |
|---|---:|---:|---:|
| Neuer `NSHostingView<HintOverlayView>` + synchrones Layout | 50 Hints | 14,60 ms | 15,57 ms |
| Derselbe Aufbau | 150 Hints | 38,37 ms | 38,98 ms |
| Derselbe Aufbau | 300 Hints | **74,82 ms** | **75,85 ms** |
| Auswahlzustand ändern + synchrones Layout im vorhandenen Host | 50 Hints | 1,64 ms | 1,76 ms |
| Derselbe Zustandswechsel | 150 Hints | 3,36 ms | 3,82 ms |
| Derselbe Zustandswechsel | 300 Hints | **6,67 ms** | **7,02 ms** |
| `ActionSearchWorker.search`, Query `com` | 300 kurze Menüeinträge | 0,99 ms | 1,39 ms |
| Dieselbe Suche | 1.000 Einträge | 1,33 ms | 1,42 ms |
| Dieselbe Suche | 5.000 Einträge | 3,79 ms | 4,15 ms |
| `ActionScanner.map` | 5.000 Einträge | 3,93 ms | 4,28 ms |
| Suchindex vorbereiten, inklusive Actor-Hop | 5.000 Einträge | 2,95 ms | 3,00 ms |

**Diese Layoutwerte sind CPU-seitige Wall-Clock-Intervalle, keine GPU-Zeiten und keine Zeit bis zum sichtbaren Pixel.**
Die Views erhalten im Test keinen echten Fensterkontext; er misst gezielt View-Aufbau/Layout. Pro Iteration werden
Autorelease-Objekte freigegeben und zwischen Iterationen 20 ms für Run-Loop-Aufräumarbeit eingeräumt.
Ein früherer enger Testloop ergab durch aufgestaute Arbeit deutlich höhere Aufbauwerte; diese werden nicht als
Produktbaseline verwendet. Der Auswahltest misst auch keine vollständige 150-ms-Animation.

Beim echten `EventTapManager.startTimerIfNeeded()` mit Mock-Maus: 64 Aufrufe in 1.014,65 ms, etwa 63,1 Updates/s.
Ein voriger Lauf lag bei 59,9 Updates/s. Das ist Event-Erzeugung, keine gemessene Cursor-FPS.

Synthetischer AX-Transport, echter Scanner: 1.000 Menüeinträge ergeben **1.000 Ergebnisse trotz Limit 300**,
5.000 ergeben 5.000. Bei 5.000 außerhalb des Displays liegenden Gruppen werden **5.001 Knoten/Batches** gelesen,
obwohl kein Ziel entsteht. Diese Tests belegen Arbeitsmenge; ihre 2,53/12,03-ms-Menüscan-Mediane enthalten **keine AX-IPC**.
Sie dürfen nicht als Xcode- oder Obsidian-Scanzeiten interpretiert werden.

Echte AX-Latenzen für die genannten Xcode-/Obsidian-Bildschirme fehlen: Beide Zielprozesse waren beim ersten Check
nicht gestartet; der Computer-Use-Zugriff auf Obsidian wurde nicht freigegeben. Keine Umgehung über alternative
AX-Dumper. Der reale Mess-Harness unterstützt nun auch Action mit/ohne Menü und Scroll, sobald der Ziel-PID und
die macOS-Accessibility-Freigabe des Test-Hosts verfügbar sind.

Die vorhandene Metrik `firstUsefulResultNanoseconds` endet beim ersten gefundenen Kandidaten. Das UI bekommt trotzdem
erst den vollständigen Snapshot. Sie misst ausdrücklich **keine Time-to-first-visible-result**.

Instruments wurde zusätzlich am selbst erzeugten sichtbaren Hint-Fenster gemessen. Frühe Aufnahmen waren
unvollständig und wurden verworfen. Der spätere, korrekt synchronisierte Baseline-Lauf enthält 121 zielbezogene
Top-Level-Updates. Deren zugeordnete Renderintervalle: p50 44,81 ms, p95 51,63 ms, Maximum 81,50 ms.
Systemweite Render-Zeilen wurden über Display und Swap-ID auf diese Updates eingeschränkt.
Der [Nachtrag](../hint-rendering.md) dokumentiert den Vergleich mit dem neuen Renderer und dessen Grenzen.
Das sind Instruments-Pipelineintervalle, keine reine GPU-Zeit oder On-glass-Messung.
Die Startdatei muss erst auf die Darwin-Benachrichtigung von
`xctrace record --notify-tracing-started <name>` hin erzeugt werden, nicht auf dessen frühe Konsolenmeldung.

## P1: 120-Hz-Bewegung ist im aktuellen Takt nicht vorgesehen

[EventTapManager+Actions.swift:103](../../mouseless/Core/EventTapManager+Actions.swift#L103): `DispatchSourceTimer`
auf der Main Queue, 16 ms Wiederholungsintervall, 8 ms Leeway. Keine Synchronisierung mit VSync.
[MouseController.swift:37](../../mouseless/Core/MouseController.swift#L37) und `computePixelsPerFrame()` rechnen
Pixel pro Tick. Verzögerte Ticks verändern die Geschwindigkeit; eine reine Verdopplung der Frequenz beschleunigt sie.
Auch Drag-Bewegung verwendet Pixel pro Tick.

Bei 120 Hz beträgt ein Bildintervall 8,33 ms. Apples AppKit-DisplayLinks können Bildschirm, Fenster oder View folgen.
Für die globale Cursorsteuerung ist ein Link zum aktuellen Zielbildschirm sinnvoll; ein verstecktes Overlay-Fenster
ist kein zuverlässiger Taktgeber, da fenstergebundene Links bei Unsichtbarkeit pausieren können.
[Apple: AppKit-DisplayLinks](https://developer.apple.com/videos/play/wwdc2023/10054/)

Umsetzung: `pixelsPerSecond × elapsedTime`, begrenztes `dt` nach Pausen, Bruchteilsakkumulator vor `Int32`-Scroll-Deltas;
gleiche Geschwindigkeiten bei 60/120 Hz und ausgelassenen Frames. Link nur während gedrückter Bewegungs-/Scrolltasten
aktiv; Zielbildschirm bei Monitorwechsel aktualisieren. Keine permanent laufende 120-Hz-Schleife im Idle.

## P1: Teurer Hint-Aufbau wiederholt sich bei jeder Aktivierung

[HintOverlayWindow.swift:116](../../mouseless/HintMode/HintOverlayWindow.swift#L116) erzeugt beim ersten Anzeigen
den Hosting-View. `dismiss()` entfernt dessen Inhalt, versetzt das Fenster, ändert sein Level und schließt es.
`HintModeController.showElements()` und `ActionModeController.commit()` erzeugen beim nächsten Aktivieren neue Fenster.
Die vorhandene Wiederverwendung wirkt **innerhalb einer Aktivierung**, nicht zwischen Aktivierungen.

300 Hints kosten im isolierten CPU-Aufbau rund neun 120-Hz-Bildintervalle. Die Differenz zwischen Neuaufbau und
State-Update ist ein belastbarer Hinweis auf großes Einsparpotenzial; **keine garantierte 68-ms-Produktverbesserung**.

Empfehlung: begrenzter Fenster-/View-Pool pro Display; zum Verbergen `orderOut`, State leeren, dieselbe Hosting-Wurzel
behalten. Lifecycle-/Retain-Cycle-Tests absichern. Fensterressourcen bei Displaywechsel/Shutdown gezielt freigeben.

Anschließend A/B-Messung: vorhandener SwiftUI-Renderer gegen eine kleine AppKit-View bzw. Canvas/CoreText-Badges.
Unveränderte Labels vorhalten, nur vorherige/neue Auswahl aktualisieren, feste Badge-Geometrie, Schatten vereinfachen.
Heute enthält jedes Badge Text, Padding, Corner-Mask, Schatten, Overlays und Animation; der globale ObservableObject-
Impuls invalidiert den gesamten Hint-Body. Kein blindes `.drawingGroup()`; Rasterisierung großer transparenter Flächen
kann zusätzliche Kosten erzeugen. Multi-Monitor später mit einzelnen Display-Fenstern statt Desktop-Union vergleichen.

## P1: Action wartet auf den gesamten Scan; große Menüs haben keine Arbeitsgrenze

[AccessibilityScanner.swift:251](../../mouseless/Accessibility/AccessibilityScanner.swift#L251) scannt alle gelieferten
Fenster und danach die Menüleiste. Erst danach dedupliziert/vergibt es Hints und liefert einen Snapshot.
Ein früher gefundener Menü-/UI-Befehl kann deshalb nicht früh erscheinen. Ein langsamer Fensterbaum blockiert auch
Menüaktionen, die keinen vollständigen Baum benötigen.

[AccessibilityScanner+Menu.swift:13](../../mouseless/Accessibility/AccessibilityScanner+Menu.swift#L13) hat
Deadline-Checkpoints, aber weder Ergebnisgrenze noch Tiefen-/Visited-Guard. Die normalen Traversierungsgrenzen gelten
hier nicht. Die Dokumentation „maximal 300 Suchkandidaten“ ist somit falsch; 100 ist nur die Ergebnisgrenze der Suche.
`visitedNodes` zählt den Menüpfad zudem nicht mit: 1.000 Menüeinträge melden `visited=1`, aber 1.002 Batch-Reads.

Empfehlung: getrennte Budgets/Ergebnisse für Menü und Bildschirmziele. Menüstruktur separat indizieren;
Enabled-/Checked-/Titelzustände und Ziel unmittelbar vor Ausführung validieren. Sichtbare Ziele in begrenzten
Arbeitsschritten liefern. Teilresultate über denselben PID-/Window-/Generation-Guard committen; Hintcodes innerhalb
der Sitzung stabil halten und Auswahl beim Eintreffen weiterer Ergebnisse erhalten. Eine stumpfe globale 300er-
Grenze vor dem Menü würde wichtige Befehle verlieren. Untermenüs bei Bedarf ergänzen, Limitierung im UI kenntlich machen.

## P1: Der AX-Scan fragt mehr ab als für sichtbare Ziele nötig

[AccessibilityScanner+Traversal.swift:21](../../mouseless/Accessibility/AccessibilityScanner+Traversal.swift#L21)
liest vollständige Knoten-Snapshots vor dem Sichtbarkeitstest. Nur das Hinzufügen eines Ziels prüft eine Überschneidung
mit einem Display. Kinder werden weiter traversiert; ein Scroll-Viewport wird nicht als Clip-Kontext weitergegeben.
`AXVisibleChildren == []` und „Attribut nicht unterstützt“ werden beide zum Fallback auf `AXChildren`.
Web-Gruppen erhöhen die effektive Tiefe nicht; `maxDepth` ist dort keine tatsächliche Rekursionstiefengrenze.

[AXAttributePlan.swift:83](../../mouseless/Accessibility/AXAttributePlan.swift#L83) fordert bei jedem Hint-/Action-Knoten
12 Attribute an: darunter Frame **und** Position/Size, Children **und** VisibleChildren sowie Description, Title, Value.
Der Transport materialisiert beide Kinderarrays. `AXValue` kann bei Editoren viel Dokumenttext enthalten, obwohl nur
ein kurzer Aktionsname benötigt wird. Ein Batch spart Roundtrips, macht aber die Payload-/Provider-Arbeit nicht kostenlos.
Zusätzlich fragt `isClickable` bei sichtbaren Nicht-Standardrollen Aktionsnamen ab.

Zu messen: AX-Walltime pro Operation/Rolle, Anzahl und Größe der Values/Kinder, Cold-vs-Warm-Electron-Aktivierung.
**Nicht gemessen:** welcher Anteil der echten Xcode-/Obsidian-Latenz auf diese Attribute entfällt.

Empfehlung: Vordergrundfenster und dessen sichtbare Scrollbereiche priorisieren; unterstützte/leere VisibleChildren
unterscheiden. Traversal- und Kandidatenattribute rollenabhängig aufteilen, große Textwerte nur bei Bedarf lesen.
Keine pauschale Offscreen-Subtree-Prüfung: Frameless-/Overflow-Container können sichtbare Kinder haben. Clip-Pruning nur
dort, wo die Containersemantik dies rechtfertigt. Zusätzlich absolutes Knoten-/Tiefenbudget und kooperative Scan-Slices.
Jede Optimierung gegen Zielabdeckung und Bedienbarkeit testen, nicht allein gegen geringere Scanzeit.

Electron-Aktivierung setzt momentan für jeden PID bei aktiviertem Support beide Attribute, ohne Erfolg auszuwerten;
`KnownElectronApps` wird hier nicht aufgerufen. Das offizielle Electron-Signal ist `AXManualAccessibility`.
Ein erfolgloser erster Versuch bleibt dennoch in `browserAccessibilityAttempts`. Capability-gesteuertes, begrenztes
Warm-up für die Vordergrund-App und definierte Retry-Strategie wären sinnvoll; nicht alle Apps ständig aktivieren.
[Electron: Accessibility](https://www.electronjs.org/docs/latest/tutorial/accessibility)

## P1: Deadlines begrenzen blockierende AX-Aufrufe nicht; Fehler enden ohne UI-Antwort

Die RequestFactory verwendet 2 s. `checkpoint()` prüft nur zwischen synchronen Aufrufen; der Transport setzt kein
`AXUIElementSetMessagingTimeout`. Ein bereits blockierender Aufruf lässt sich durch Task-Cancellation nicht abbrechen.
Der gemeinsame serielle Executor kann dadurch neue Aktivierungen und Zielaktionen verzögern.
`perform()` prüft Deadline/Cancellation nur beim Eintritt, nicht während der Menü-/Parent-Auflösung oder direkt vor
dem Effekt. Menüauflösung durchsucht rekursiv auch nicht passende Zweige.

[LatestScanCoordinator.swift:58](../../mouseless/Accessibility/LatestScanCoordinator.swift#L58) schluckt Scanfehler
mit einer Debug-Meldung. Action kann auf „Scanning actions…“ bleiben; Hint kann ohne Matcher aktiv bleiben und
Eingaben konsumieren. Bei Deadline-Verletzung wird keine bereits gefundene Teilmenge veröffentlicht.

Empfehlung: terminales Ergebnis (`complete`, `partial`, `failed`, `cancelled`), klare UI-Rückmeldung, begrenzte
pro-Operation-Timeouts und Checkpoints bei der Zielauflösung. Vor dem Effekt erneut Generation/Deadline prüfen.
Die SDK-Dokumentation sagt: Ein Timeout auf einem Application-AX-Objekt gilt nur für dieses Objekt, nicht automatisch
für alle Kinder. Globales Client-Timeout oder Einstellungen an jedem tatsächlich verwendeten Handle bewusst wählen.
Bei `AXPress` kann eine Zeitüberschreitung ein **unbekanntes Ergebnis** bedeuten: kein blinder CGEvent-Retry.

## P1: Cache ist machbar, aber „anders klicken“ reicht nicht

[ActionModeController.swift:233](../../mouseless/ActionMode/ActionModeController.swift#L233) nutzt bereits `AXPress`
bzw. `AXShowMenu`. Hint validiert zunächst und verwendet danach einen synthetischen Mausclick.
[AccessibilityScanner+TargetResolution.swift:5](../../mouseless/Accessibility/AccessibilityScanner+TargetResolution.swift#L5)
sucht für beide aber am **alten Frame-Zentrum** und steigt höchstens fünf Parents auf. Geprüft werden Rolle/Subrolle,
Identifier oder Label und Frame-Überlappung. Die 8-Punkte-Erweiterung ist kein strenger Positionsabweichungstest.

Reproduzierter Gegenbeweis: Originalknoten 6001 (`AXButton`, Label `Open`) wird durch Knoten 6002 mit gleichem Label und
Frame ersetzt. `.press` liefert **`.performed`**, obwohl die Zielidentität gewechselt hat. Das Fixture führt keinerlei
Systemaktion aus. Der bisherige Regressionstest deckt nur den Fall eines **anderen** Labels ab.
Auch `AXIdentifier` ist nicht generell ein globaler, dauerhafter Business-Key; virtualisierte Zeilen können Identitäten
und Handles wiederverwenden. AX garantiert keine atomare Transaktion „prüfe DOM und klicke“ über Prozessgrenzen hinweg.

Sinnvolle Aufteilung:

| Cacheinhalt | Lebensdauer | Bedingung für Nutzung |
|---|---|---|
| Suchtexte, normalisierte Strings, Menüstruktur | Prozess-/Fenster-/Inhaltsgeneration | Nur Kandidaten; veränderliche Metadaten erneut lesen |
| Zielregistrierung mit opaque Token und actor-internem AX-Handle | kurze, begrenzte Sitzung; Prozess-/Fensterbindung | Frische Rolle, Containerkontext, Semantik und passende Generation |
| Bildschirmgeometrie und Sichtbarkeit | Layout-/Scroll-Epoche | Nach Scroll sofort untrusted; vor Darstellung/Koordinatenaktion erneuern |
| Fenster und gerenderte Badge-Ressourcen | UI-Lifecycle | Unabhängig von AX-Zielfrische wiederverwendbar |

Die öffentliche API bleibt Sendable/value-only; AX-Handles bleiben auf dem Scanner-Executor. Ein Token ist ein
Lookup-Schlüssel, keine Zusage, dass das Ziel noch dasselbe ist. Bei uneindeutiger Identität: Teilbaum frisch auflösen
oder Aktion verwerfen. Für geeignete Controls bevorzugt semantisch ausführen; für Rechts-/Mehrfach-/Modifier-Klick,
Textposition und Drag einen frisch validierten Koordinatenpfad behalten. `AXPress` ist kein universeller Maus-Ersatz.

Scroll-/Layout-Signale invalidieren **Geometrie**, nicht automatisch den ganzen Suchindex. Der Event-Tap beobachtet
derzeit keine `scrollWheel`-Events; Hint/Action beobachten nur App-Wechsel. Ergänzen: eigene Scroll-/Drag-Effekte,
Trackpad/Maus-Scroll einschließlich Momentum, relevante AX-/Fenster-/Display-Ereignisse. Nach Beruhigung begrenzt
nachscannen. Events sind Hinweise, keine Vollständigkeitsgarantie: programmgesteuertes Scrollen und Virtualisierung
erfordern weiterhin Zielvalidierung. Alte Hint-Positionen währenddessen ausblenden/erneuern, nicht anklickbar lassen.

## P2: Absichtliche Wartezeiten und Eingabe-Rennen

`ActionModeController.updateQuery()` wartet fest **30 ms** vor der Hintergrundsuche: 3,6 Bildintervalle bei 120 Hz,
unabhängig davon, dass 300 kurze Kandidaten im Test in rund 1 ms verarbeitet werden. Latest-query-wins existiert bereits.
Für kleine/warm indizierte Daten unmittelbar starten, schnellere Eingaben coalescen; adaptive Verzögerung nur für
nachgewiesen teure Lasten. Große Unicode-Werte müssen separat gemessen werden.

Die alte `filteredItems`-Liste bleibt bis zum Suchcommit ausführbar. Tippen und sofort Enter kann somit den Treffer der
vorigen Query ausführen; der Commit-Guard schützt neue Ergebnisse, nicht `executeSelected()`. Ausführung an die aktuelle
Query-/Datengeneration binden. Beim Hint-Start werden Zeichen ohne vorhandenen Matcher verworfen, obwohl der Tap sie
konsumiert. Eingaben sitzungsgebunden puffern oder Bereitschaft zuverlässig anzeigen.

Hint-/Grid-Klickpfade warten zusätzlich feste **50 ms** nach Cursorbewegung (`scheduleDelayedEffect`). Zwischen
Zielvalidierung und Mausclick liegt damit auch ein vermeidbares Race-Fenster. Ereignisreihenfolge bzw. semantische
Aktion prüfen und die pauschale Wartezeit nur entfernen, wenn reale Apps inklusive Drag/Modifier/Momentum korrekt bleiben.

Action-Einblendung: Spring-Response 250 ms. Auswahl scrollt immer animiert für 80 ms zur Listenmitte; Hint-Auswahl
animiert Größe/Padding/Schatten 150 ms. Das sind Designparameter, keine gemessenen Blockadezeiten. Bei schnellem
Key-Repeat kann sich die Darstellung aber ständig bewegen. Bereits sichtbare Zeilen nicht zentrieren, Auswahlgeometrie
fest halten und `animationsEnabled`/Reduce Motion konsequent berücksichtigen; Action/Hint ignorieren den Toggle heute.

## Weitere Effizienzbefunde

- Grid hat bereits Canvas und einen Geometriecache. „Canvas“ bedeutet trotzdem nicht „ein GPU-Drawcall“: Pro Label
  wird ein eigener `drawLayer` mit Blur verwendet. Vor weiteren Änderungen dessen Renderkosten separat messen.
- `MouseController.moveTo()` erzeugt und storniert pro Tick einen 2-s-DispatchWorkItem. Ein späteres,
  bewegungssitzungsgebundenes Invalidieren kann Allokationen/Wakeups reduzieren; nicht der erste Engpass.
- Scrollziel wird alle 2 s mit 500 ms Leeway validiert. Das ist keine unmittelbare Absicherung gegen Layoutänderung.
- Kein Beleg für einen produktiven Memory-Leak oder einen bestimmten Energieverbrauch. Allocations/RSS und
  Wakeups müssen in längeren Aktivieren/Deaktivieren- und Idle-Loops gemessen werden.
- MainActor-Mapping wächst mit unbeschränkten Menüeinträgen. Die eigentliche Fuzzy-Suche und AX-IPC liegen bereits
  korrekt außerhalb des MainActor. Kein pauschales „alles auf Background verschieben“ nötig.

## Abnahmekriterien für V1

Vorgeschlagene Produktbudgets, **noch keine erreichten Werte**. Apple trennt Hangs von Hitches: Bereits ein verpasstes
8–16-ms-Refreshintervall kann sichtbar werden. p95/p99 und einzelne lange Frames ausweisen, keine reine Durchschnitts-FPS.
[Apple: Responsiveness](https://developer.apple.com/documentation/xcode/understanding-user-interface-responsiveness)

| Messpunkt | Startbudget / Nachweis |
|---|---|
| Main-Thread-Arbeit pro wiederholtem Auswahl-/Hint-Update | p95 unter 2 ms; Render-/Compositor-Budget separat |
| Sichtbare Reaktion auf Key-Repeat | keine wiederkehrenden verpassten 120-Hz-Frames im Referenzlauf |
| Öffnen, erste brauchbare Aktionen | warm p95 unter 50 ms; cold separat, sofortige Ladeanzeige |
| Vollständiger Scan | separat berichten; große Bäume dürfen frühe Bedienbarkeit nicht blockieren |
| Klickentscheidung | aktuelle Generation und eindeutiges Ziel; keine alte Query/Geometrie ausführen |
| Geschwindigkeit | gleiche Strecke je Sekunde bei 60/120 Hz und kontrollierten Tick-Ausfällen |
| Effizienz | keine periodischen Scans im Idle; begrenzter Cache, stabiles RSS nach 100 Aktivierungen |

Referenzmatrix: Xcode mit Projekt-Navigator/Inspector/Editor, Obsidian mit großem Filetree/langer Note/Suche,
kleine native App als Kontrolle; jeweils cold, warm, nach Scroll/Momentum, Resize, App-/Fensterwechsel, 1–2 Displays.
Mindestens 30 vergleichbare Wiederholungen; p99 erst mit ausreichend großen Stichproben beurteilen. Scans und
Render-Traces getrennt erfassen, um Instrumentierungs-Overhead sichtbar zu machen.

Neue Signposts: `KeyReceived`, `ScanQueued`, `ScanStarted`, `FirstBatchCommitted`, `SearchCommitted`,
`OverlaySubmitted`, `TargetResolved`, `ActionPosted`. Erst die Zuordnung zu tatsächlich präsentierten Frames liefert
Rendering-/Interaktionslatenz. `orderFrontRegardless`, SwiftUI `body` und CATransaction-Completion sind keine Pixel-Uhr.
[Apple: SwiftUI Instruments](https://developer.apple.com/videos/play/wwdc2025/306/)

## Wiederholen

Vom Repository-Root aus; Ergebnis-/Buildpfade nach Bedarf variieren. Die Audit-Tests sind im normalen Gate deaktiviert.

```sh
TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 xcodebuild test \
  -scheme mouseless -configuration Release -enableCodeCoverage NO \
  -destination 'platform=macOS' -derivedDataPath /tmp/mouseless-perf-audit-build \
  -only-testing:mouselessTests/PerformanceAuditTests -parallel-testing-enabled NO \
  -resultBundlePath /tmp/mouseless-perf-results.xcresult \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
```

Rot-fähiger Identitätsnachweis: zusätzlich `TEST_RUNNER_MOUSELESS_AUDIT_ASSERT_CONTRACTS=1` und nur
`-only-testing:mouselessTests/PerformanceAuditTests/testTraversalAndIdentityContracts` ausführen.
Bereits ausgeführt; erwarteter Fehler: `("performed") is not equal to ("staleTarget")`.
Das ist ein dokumentierter offener Produktfehler, kein behobener Regressionstest.

Für reale AX-Messungen denselben Release-Aufruf mit
`-only-testing:mouselessTests/AccessibilityRealWorkloadHarnessTests`,
`TEST_RUNNER_MOUSELESS_AX_PERF_PID=<target-pid>` und
`TEST_RUNNER_MOUSELESS_AX_PERF_SCOPE=actions` verwenden. Weitere Scopes: `hints`, `actions-no-menu`, `scroll`.
Der reale Harness nutzt weiterhin 5 Samples und 10 s Deadline; die Produktionsdeadline beträgt 2 s.
Die ersten fünf Werte sind explorativ, keine belastbare p99-Verteilung.

`testVisibleHintTrace` wartet optional auf `<MOUSELESS_AUDIT_TRACE_READY_PATH>.start`, nachdem es seinen Test-PID
in die Ready-Datei geschrieben hat. Erst Instruments an diesen PID anhängen, dann die Startdatei erzeugen.
Es zeigt ausschließlich 300 synthetische Hint-Badges und wechselt deren Auswahl 180-mal mit 33 ms Mindestabstand;
kein Lesen/Klicken fremder App-Inhalte. Eindeutige neue Ready-Pfade je Run verwenden.

## Validierung

Ursprünglicher Code: Build erfolgreich, 175 Tests bestanden, 1 opt-in AX-Test übersprungen.
Nach Ergänzung der Messungen: vollständiger Build erfolgreich, 175 Tests bestanden, 6 opt-in Tests übersprungen.
Strict SwiftLint: 0 Verstöße in 112 Dateien; SwiftFormat: 0/113 Dateien zu ändern.
Strict SwiftLint: ursprünglich 0 Verstöße; SwiftFormat ursprünglich 0 Dateien zu ändern.
Release-Messlauf: 4 Audit-Tests bestanden, sichtbarer Trace-Test ohne explizite Aufnahme übersprungen.
Identitäts-Gegenprobe: bewusst rot, wie oben beschrieben. Diese Audit-Phase enthielt keine Produktoptimierung.
Die spätere Renderer-Implementierung und deren Validierung stehen im verlinkten Nachtrag.

Die ersten sandboxed Builds scheiterten am Swift-Macro-Server; außerhalb der Sandbox erfolgreich.
Release-Tests benötigen zusätzlich `ENABLE_TESTABILITY=YES`; ohne diesen Schalter ist `@testable import` unzulässig.
Ein älterer SwiftFormat-Konfigurationsschlüssel erzeugt eine Deprecation-Warnung; kein neuer Formatierungsverstoß.
