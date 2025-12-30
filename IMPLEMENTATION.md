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

Um Performance-Probleme (Blocking UI) zu vermeiden, nutzen wir moderne Swift Concurrency (`async/await` und `TaskGroup`).

#### Optimierungsstrategien:

1.  **Concurrency:**
    Statt die App als einen großen Baum zu traversieren, holen wir uns die Liste der Fenster (`AXWindows`) und starten für jedes Fenster einen parallelen `Task`.

2.  **Early Pruning (Ast-Abschneidung):**
    *   **IsOnScreen:** Bevor wir teure Attribute (Rolle, Actions) lesen, prüfen wir `AXPosition` und `AXSize`. Wenn das Element nicht im Screen-Rect liegt → `return`.
    *   **Leaf Roles:** Wenn wir einen `AXButton` finden, scannen wir dessen Kinder nicht mehr. Wir gehen davon aus, dass wir den Button klicken wollen, nicht das Icon darin.
    *   **Hidden Check:** `AXHidden`-Attribute werden respektiert.

3.  **Deduplizierung (`postProcess`):**
    Oft melden Apps Container (Gruppen) und darin liegende Elemente (Buttons) mit fast identischen Koordinaten.
    *   Wir sortieren Elemente nach Größe (kleinste zuerst).
    *   Wir entfernen Elemente, die geometrisch fast identisch zu bereits gefundenen Elementen sind.

### Overlay System (`HintOverlayWindow.swift`)

Das Overlay ist ein `NSWindow`, das den gesamten Bildschirm abdeckt (`.fullScreenAuxiliary`).

*   **Coordinate Space:** `AXUIElement` liefert Koordinaten in "Global Screen Coordinates" (Y = 0 ist oben).
*   **SwiftUI Integration:** Wir nutzen `NSHostingView`.
*   **Positionierung:** Wichtig ist die Nutzung von `ZStack(alignment: .topLeading)`. Damit entsprechen die SwiftUI `.position(x, y)` Koordinaten exakt den globalen Screen-Koordinaten.

## 3. Bekannte Hürden & Workarounds

### Electron Apps (VS Code, Discord)
*   **Problem:** Diese Apps nutzen oft nicht standardkonforme AX-Rollen oder verschachteln Inhalte tief in `AXWebArea`.
*   **Lösung:** Der Scanner prüft explizit auf `AXActions` ("AXPress"), auch wenn die Rolle generisch (`AXGroup`) ist.

### Sandbox Permission
*   **Problem:** `AXErrorCannotComplete` (-25211).
*   **Lösung:** Sandbox im Xcode Target deaktivieren und `tccutil reset Accessibility` ausführen.

### Border Detection
*   Aktuell nutzen wir eine einfache Rechteck-Erkennung.
*   **Future:** Nutzung von `AXPath` (falls verfügbar) für nicht-rechteckige Buttons.