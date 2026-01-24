# Electron App Accessibility

Electron-Apps (VS Code, Discord, Slack, Obsidian, etc.) haben spezielle Accessibility-Anforderungen, die sich von nativen macOS-Apps unterscheiden.

## Das Problem

### 1. Accessibility ist standardmäßig deaktiviert

Electron deaktiviert den Accessibility-Tree aus Performance-Gründen. Ohne explizite Aktivierung meldet eine Electron-App **keine UI-Elemente** an die macOS Accessibility API.

**Symptom:** Hint Mode findet 0 Elemente in Electron-Apps.

**Lösung:** Wir setzen `AXManualAccessibility = true` auf die App, bevor wir scannen. Das triggert Electron, seinen A11y-Tree zu generieren.

```swift
// ConcurrentAccessibilityScanner.swift
AXUIElementSetAttributeValue(
    appElement,
    "AXManualAccessibility" as CFString,
    true as CFTypeRef
)
```

Referenz: [Electron Accessibility Docs](https://www.electronjs.org/docs/latest/tutorial/accessibility)

---

### 2. Extrem tiefe Verschachtelung

Electron/Chromium-Apps wrappen jeden DOM-Node in `AXGroup`-Container. Eine einfache Button-Hierarchie:

```
Native App:     AXWindow → AXToolbar → AXButton (Tiefe 3)
Electron App:   AXWindow → AXGroup×20 → AXWebArea → AXGroup×10 → AXButton (Tiefe 32)
```

**Symptom:** Mit Standard-Tiefe (15) werden viele Elemente nicht gefunden.

**Lösungen:**

1. **WebArea-Optimierung:** Wir suchen zuerst nach `AXWebArea` (der Web-Content-Container) und starten den Scan dort mit Tiefe 0. Das spart die Chrome-UI-Wrapper.

2. **Container-Rollen ignorieren:** `AXGroup` und `AXGenericElement` erhöhen die Tiefe nicht, da sie nur leere Wrapper sind.

```swift
// Smart depth: Container-Rollen zählen nicht
let isContainerRole = role == "AXGroup" || role == "AXGenericElement"
let nextDepth = isContainerRole ? depth : depth + 1
```

---

### 3. Fehlende Actions (App-spezifisch)

Manche Electron-Apps (z.B. Obsidian) implementieren Accessibility schlecht:
- Elemente haben keine `AXPress`-Action
- Klickbare Elemente sind als `AXStaticText` oder `AXImage` markiert
- Buttons fehlen komplett

**Symptom:** Sehr wenige klickbare Elemente gefunden, obwohl UI voll ist.

**Diagnose-Beispiel:**

| App | Klickbar | AXButton | AXStaticText |
|-----|----------|----------|--------------|
| VS Code | 81 | 46 | 139 |
| Obsidian | 7 | 7 | 185 |

**Aktueller Status:** Kein Workaround möglich. Die App muss Accessibility korrekt implementieren.

**Mögliche zukünftige Lösung:** Heuristik basierend auf Frame-Größe und Position (falls Element "klickbar aussieht").

---

## Implementierung in mouseless

### Setting

```swift
// UserSettings
@AppStorage("electronAccessibilityEnabled") var electronAccessibilityEnabled = true
```

UI-Toggle in: Settings → General → Hint Mode → "Enable Electron App Support"

### Scanner-Flow

```
1. App fokussiert
2. AXManualAccessibility setzen (falls Electron-Support an)
3. AXWebArea suchen (max 15 Ebenen tief)
4. Falls gefunden:
   - WebArea mit Tiefe 0 scannen (volle Tiefe für Web-Content)
   - Rest (Toolbars) flach scannen (max 10)
5. AXGroup/AXGenericElement erhöhen Tiefe nicht
6. Standard hintScanningDepth (15) reicht jetzt für die meisten Apps
```

---

## Diagnose-Tool

```bash
# Fokussiere die zu analysierende App, dann:
sleep 3 && swift tools/ax-dumper.swift 50
# Ergebnis in /tmp/ax-dump.txt
```

### Wichtige Metriken

- **AXWebArea depth:** Wo beginnt der Web-Content?
- **Clickable elements:** Wie viele wurden erkannt?
- **Elements with AXActions:** Haben Elemente überhaupt Actions?
- **AXGroup in paths:** Wie viele Container-Wrapper?

---

## Bekannte App-Kompatibilität

| App | Status | Anmerkung |
|-----|--------|-----------|
| VS Code | ✅ Gut | Viele Elemente, tiefe Struktur |
| Discord | ✅ Gut | Standard Electron |
| Slack | ✅ Gut | Standard Electron |
| Obsidian | ⚠️ Eingeschränkt | Wenig A11y-Info, nur Window-Buttons |
| Figma | 🔍 Ungetestet | |
| Notion | 🔍 Ungetestet | |

---

## Referenzen

- [Electron Accessibility Tutorial](https://www.electronjs.org/docs/latest/tutorial/accessibility)
- [GitHub Issue: AXManualAccessibility](https://github.com/electron/electron/issues/7206)
- [Chromium Accessibility](https://www.chromium.org/developers/design-documents/accessibility/)
