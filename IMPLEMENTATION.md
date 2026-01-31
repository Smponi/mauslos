# Implementation Details

Dieses Dokument richtet sich an Entwickler und erklärt die komplexen Teile der Implementierung, insbesondere den Hint Mode und die Event-Verarbeitung.

## 1. Event Tap Manager (`Core/EventTapManager.swift`)

Wir nutzen einen `CGEventTap`, der am `headInsertEventTap` platziert ist. Das bedeutet, wir sehen Events, bevor sie die fokussierte App erreichen.

### Ablauf
1.  **Filterung:** Wir abonnieren nur `.keyDown`, `.keyUp` und `.flagsChanged`.
2.  **State Machine:**
    *   Ist der *Activation Modifier* (z.B. Option ⌥) gedrückt?
    *   Falls JA: Prüfe Tastendruck gegen `KeyBindings`.
    *   Falls MATCH: Rückgabe von `nil` (Event wird "verschluckt" und nicht ans System weitergereicht) + Ausführung der Action.
    *   Falls NEIN: `Unmanaged.passUnretained(event)` (Event geht normal weiter).

> **Achtung:** Der EventTap läuft in einem eigenen RunLoop Source. Blocking-Operationen hier drin frieren den Input des gesamten Systems ein! Teure Operationen müssen asynchron ausgelagert werden.

## 2. Hint Mode (`HintMode/`)

Der Hint Mode ist das technisch anspruchsvollste Feature. Er muss in < 200ms tausende UI-Elemente scannen.

### Der Scanner (`ConcurrentAccessibilityScanner.swift`)

> Details: siehe `docs/OPTIMIZATION_PLAN.md`

Jeder `AXUIElementCopyAttributeValue`-Aufruf ist ein synchroner Mach-IPC-Roundtrip zum Zielprozess (~0.3-1ms). Bei 1000+ Nodes wird das zum Bottleneck.

#### Architektur-Entscheidungen:

1.  **Batch IPC (`AXUIElementCopyMultipleAttributeValues`):**
    6 Attribute (role, subrole, position, size, hidden, children) werden in **1 IPC-Call** statt 6+ geholt. Reduziert Roundtrips pro Node um ~5x.

2.  **Concurrency:**
    Fenster-Liste (`AXWindows`) holen → für jedes Fenster einen parallelen `Task` starten.

3.  **Role-First Rejection:**
    Role wird aus dem Batch-Ergebnis **vor** der Frame-Extraktion geprüft. Irrelevante Roles (AXScrollBar, AXSplitter, etc.) werden ohne jede weitere Verarbeitung abgelehnt.

4.  **Scan Bounds (Xcode-Fix):**
    *   `maxElements = 300` — globaler Cap mit Early Termination.
    *   `maxChildrenPerNode = 50` — verhindert Explosion bei großen Tabellen/Outlines.
    *   `AXTextArea` als Stop-Role — Code-Editoren haben tausende AXStaticText-Kinder pro Editor.
    *   `isWebContent`-Flag — Container-Depth-Skip nur für Electron (native Apps zählen ehrlich).

5.  **Viewport-Aware Scanning (clipRect):**
    *   `clipRect` wird durch die Rekursion propagiert und an Scroll-Containern (AXScrollArea, AXList, AXOutline, AXTable) verengt.
    *   Kinder außerhalb des sichtbaren Viewports werden sofort nach Frame-Extraktion abgelehnt — kein Clickability-Check, keine Rekursion.
    *   Bei Xcode File Navigator (500+ Rows, ~30 sichtbar): ~94% weniger IPC-Calls für den Navigator.

6.  **Early Pruning:**
    *   **Visibility:** Frame aus Batch extrahiert, gegen gecachtes `screenFrame`/`clipRect` geprüft.
    *   **Leaf Roles:** Buttons, Links etc. → Kinder nicht scannen.
    *   **Hidden Check:** Aus Batch-Ergebnis, kein extra IPC.

7.  **Deduplizierung (`postProcess`):**
    Spatial-Hash-Grid (15px Zellgröße) für O(n)-Deduplizierung statt O(n²). Sortiert nach Beschreibungs-Qualität und Elementgröße.

### Overlay System (`HintOverlayWindow.swift`)

Das Overlay ist ein `NSWindow`, das den gesamten Bildschirm abdeckt (`.fullScreenAuxiliary`).

*   **Coordinate Space:** `AXUIElement` liefert Koordinaten in "Global Screen Coordinates" (Y = 0 ist oben).
*   **SwiftUI Integration:** Wir nutzen `NSHostingView`.
*   **Positionierung:** Wichtig ist die Nutzung von `ZStack(alignment: .topLeading)`. Damit entsprechen die SwiftUI `.position(x, y)` Koordinaten exakt den globalen Screen-Koordinaten.

## 3. Bekannte Hürden & Workarounds

### Electron Apps (VS Code, Discord)
*   **Problem:** Diese Apps nutzen oft nicht standardkonforme AX-Rollen oder verschachteln Inhalte tief in `AXWebArea`.
*   **Lösung:** Der Scanner prüft explizit auf `AXActions` ("AXPress", "AXShowMenu", "AXPick", etc.), auch wenn die Rolle generisch ist.
*   **Unterstützte Rollen:** `AXGroup`, `AXImage`, `AXStaticText`, `AXCell`, `AXRow`, `AXOutlineRow`, `AXTreeItem`, `AXListItem`, `AXHeading`, `AXParagraph`, `AXGenericElement`
*   **Frame Detection:** Fallback zu `AXFrame` Attribut wenn `AXPosition`/`AXSize` nicht verfügbar.

**VSCode Accessibility aktivieren:**
1. Öffne Settings (⌘,)
2. Suche nach "accessibility"
3. Setze "Editor: Accessibility Support" auf "on"
4. Alternativ: `"editor.accessibilitySupport": "on"` in settings.json

*   **Tipp:** Falls Elemente nicht erkannt werden, Scan Depth in Settings erhöhen (Default: 15, max: 50).

### Sandbox Permission
*   **Problem:** `AXErrorCannotComplete` (-25211).
*   **Lösung:** Sandbox im Xcode Target deaktivieren und `tccutil reset Accessibility` ausführen.

### Border Detection
*   Aktuell nutzen wir eine einfache Rechteck-Erkennung.
*   **Future:** Nutzung von `AXPath` (falls verfügbar) für nicht-rechteckige Buttons.

## 4. Grid Mode (`GridMode/`)

Grid Mode bietet präzise Zwei-Tasten-Navigation mit Liquid Glass UI (macOS 26+).

### State Machine (`GridModeController.swift`)

```swift
enum GridModeState {
    case selectingColumn          // Warte auf Spalten-Taste (A-;)
    case selectingCell(column: Int)  // Warte auf Zellen-Taste (Q-/)
    case cellSelected(column: Int, row: Int)  // Feinpositionierung möglich
}
```

### Ablauf
1.  **Aktivierung** (`G`): Zeigt 10×30 Grid mit Liquid Glass Effekt.
2.  **Spalte wählen**: Drücke A-; (Home Row) → Spalte wird hervorgehoben.
3.  **Zelle wählen**: Drücke Q-/ (alle 30 Tasten) → Cursor springt zum Zellmittelpunkt.
4.  **Aktion**: Space/Enter = Klick, oder Sub-Zellen-Taste für Feinpositionierung.
5.  **Backspace**: Geht einen Schritt zurück.

### Liquid Glass UI (`GridOverlayView.swift`)

```swift
GlassEffectContainer(spacing: 0) {
    ForEach(cells) { cell in
        Rectangle()
            .fill(.clear)
            .glassEffect(.regular.tint(columnColor).interactive(), in: .rect(cornerRadius: 2))
    }
}
```

Rainbow-Farbschema als Glass Tints für schnelle visuelle Spalten-Identifikation.

## 5. Logging (`Core/Logger.swift`)

Opt-in Logging via OSLog mit Kategorien und Leveln.

### Kategorien
- `eventTap`, `hintMode`, `gridMode`, `mouse`, `accessibility`, `settings`

### Level
- `debug`, `info`, `warn`, `error`

### Aktivierung
Settings → Developer → "Enable Debug Logging" aktivieren.

Logs erscheinen in Console.app (Filter: `mouseless`).