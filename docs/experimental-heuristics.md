# Experimental Heuristics für Electron/Chromium Apps

> Implementiert: Januar 2025

## Problem

Apps wie Obsidian haben schlechte Accessibility-Implementierung:
- Nur ~7 klickbare Elemente gefunden trotz voller UI
- Elemente als `AXStaticText`/`AXImage` statt `AXButton` markiert
- Kein `AXPress` Action auf interaktiven Elementen
- `aria-label` wird als `AXDescription` exponiert, aber Standard-Detection ignoriert es

## Lösung

Opt-in Heuristics die klickbare Elemente ohne Standard-AX-Actions erkennen.

### Setting

```
Settings → General → Hint Mode → "Experimental Heuristics"
```

`@AppStorage("experimentalHeuristicsEnabled")` in `UserSettings`

### Heuristics-Logik

**File:** `ConcurrentAccessibilityScanner.swift` → `isElementClickableByHeuristics()`

1. **Frame-Check zuerst** (keine AX-Calls) - Button-ähnliche Größe: 16-400px breit, 16-60px hoch
2. **AXFocusable** für Groups/Images - fokussierbare Elemente sind meist interaktiv
3. **DOM-Klassen** (Electron/Chromium) - Patterns: `btn`, `button`, `click`, `link`, `tab`, `action`

### Description-Extraction

**File:** `ConcurrentAccessibilityScanner.swift` → `getEnhancedDescription()`

Priorität:
1. `AXDescription` (= `aria-label` in HTML)
2. `AXTitle`
3. `AXValue` (für Text-Elemente, max 40 chars)

**Wichtig:** `getString()` in AXUIElement-Extension gibt `nil` für leere Strings zurück, sonst fällt `bestLabel()` nicht durch zu AXDescription.

### Deduplizierung

**Problem:** Parent-Element (AXGroup) hat `aria-label`, Kind-Element (AXImage) hat nur generische RoleDescription → Kind gewinnt bei size-based Dedup.

**Lösung:** Spatial Hashing O(n) statt O(n²), Elemente mit guter Description (length >= 3) bevorzugen.

## Performance-Optimierungen

### Vorher → Nachher

| Bereich | Vorher | Nachher |
|---------|--------|---------|
| `postProcess` | O(n²) + AX-Calls im Sort | O(n) Spatial Hash, keine AX-Calls |
| `getEnhancedDescription` | 7 AX-Calls | max 3, early return |
| `isElementClickableByHeuristics` | 4 AX-Calls immer | Frame-check first, max 2 |

### Pre-Caching

**File:** `HintCacheManager.swift`

- Scannt im Hintergrund wenn App in Vordergrund kommt (100ms delay)
- Cache gültig für 3 Sekunden
- `HintModeController` nutzt Cache wenn verfügbar → instant Hint Mode
- Cache wird nach Nutzung invalidiert

**Start:** `AppDelegate.startEventTap()` → `HintCacheManager.shared.startWatching()`

## Offene Punkte / Verbesserungspotential

### Unsicherheiten

1. **Cache-Invalidierung:** 3 Sekunden ist arbiträr. UI kann sich schneller ändern (Dropdown öffnen, Tab wechseln). Evtl. sollte der Cache bei jedem UI-Event invalidiert werden, aber das ist schwer zu detecten.

2. **Spatial Hash Cell Size:** 15px ist arbiträr. Zu klein = mehr false negatives bei Dedup, zu groß = mehr false positives.

3. **Heuristics false positives:** Button-sized + focusable kann auch nicht-klickbare Elemente matchen. Evtl. brauchen wir eine Blacklist für bestimmte DOM-Klassen.

### Verbesserungspotential

1. **Parallele Scans:** `scanRecursively` ist single-threaded. Könnte pro Top-Level-Child parallelisieren (aber Synchronisation der `results` array ist tricky).

2. **Inkrementelle Updates:** Statt komplettem Re-Scan nur geänderte Teile des AX-Trees updaten. Braucht aber Change-Detection.

3. **AX Attribute Batching:** Theoretisch kann man mehrere Attribute auf einmal fetchen mit `AXUIElementCopyMultipleAttributeValues`, aber das ist in Swift umständlich.

4. **WebArea-Optimierung:** Electron-Apps haben oft einen `AXWebArea` Container. Könnte diesen direkt anspringen statt durch Wrapper zu traversieren.

5. **Element-Priorität für Action Mode:** Aktuell werden alle Hint-Elemente gleich behandelt. Könnte Elemente mit guter Description höher ranken.

6. **Memory:** `HintCacheManager` hält `[HintableElement]` mit `AXUIElement` Referenzen. Bei großen Apps könnte das viel Memory sein. Evtl. nur Frames + Descriptions cachen, AXUIElement bei Bedarf neu holen.

## Files geändert

| File | Änderung |
|------|----------|
| `MouseAction.swift` | `experimentalHeuristicsEnabled` Setting |
| `SettingsProviding.swift` | Protocol property |
| `ConcurrentAccessibilityScanner.swift` | Heuristics, optimierte Description, Spatial Hash Dedup |
| `SettingsView.swift` | Toggle UI |
| `HintCacheManager.swift` | NEU - Pre-caching |
| `HintModeDelegate.swift` | Cache-Nutzung in `activate()` |
| `AppDelegate.swift` | Cache-Manager Start |
| `ActionScanner.swift` | `hint.description` vor `bestLabel()` |
| `MockDependencies.swift` | Test-Mock updated |

## Test-Anleitung

1. Settings → General → Hint Mode → "Experimental Heuristics" aktivieren
2. Obsidian öffnen
3. Hint Mode triggern
4. Sollte deutlich mehr Elemente finden (~50+ statt ~7)
5. Action Mode: Elemente sollten Labels wie "Open graph view" haben
