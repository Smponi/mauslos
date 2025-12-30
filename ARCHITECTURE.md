# Architecture Overview

Dieses Dokument beschreibt die High-Level-Architektur von Mouseless, die Sicherheitsimplikationen und die Designentscheidungen.

## Core Design

Mouseless fungiert als **Event Interceptor** und **Input Synthesizer**. Die Architektur basiert auf drei Hauptsäulen:

1.  **Input Monitoring (The Ears):** Abfangen globaler Tastaturevents.
2.  **Mouse Control (The Hands):** Synthetisierung von Maus-Events.
3.  **UI Analysis (The Eyes):** Scannen der Bildschirminhalte über die Accessibility API.

```mermaid
graph TD
    User[User Input] -->|CGEventTap| EventManager
    EventManager -->|Key Match?| ActionDispatcher
    EventManager -->|No Match| System[System Pass-through]
    
    ActionDispatcher -->|Move/Click| MouseController
    ActionDispatcher -->|Hint Mode| HintController
    
    MouseController -->|CGEvent Post| System
    
    HintController -->|Scan Request| ConcurrentScanner
    ConcurrentScanner -->|AXUIElement| System
    ConcurrentScanner -->|Overlay Data| OverlayWindow
    OverlayWindow -->|Visuals| User
```

## Tech Stack & Frameworks

### Warum native Frameworks?
Mouseless muss extrem performant sein und tief ins System eingreifen. Cross-Plattform-Lösungen (Electron etc.) haben keinen Zugriff auf Low-Level `CGEvent` APIs oder wären zu langsam für das Echtzeit-Rendering des Cursors.

| Komponente | Framework | Begründung |
|------------|-----------|------------|
| **Core Logic** | `Foundation` / `Swift` | Typsicherheit, Concurrency (`async/await`). |
| **Input** | `CoreGraphics` (`CGEventTap`) | Einzige API, die globale Inputs *vor* anderen Apps abfangen kann. |
| **UI Scanning** | `ApplicationServices` (`AXUIElement`) | Zugriff auf den UI-Baum (DOM-ähnlich) von Drittanbieter-Apps. |
| **Overlay UI** | `AppKit` + `SwiftUI` | `NSWindow` für transparente Overlays, `SwiftUI` für deklaratives UI-Design. |

### Warum AppKit/SwiftUI (und nicht UIKit)?
macOS nutzt **AppKit** als natives UI-Framework. UIKit existiert primär auf iOS. Zwar gibt es *Catalyst* (UIKit auf macOS), aber für System-Tools wie Mouseless benötigen wir Low-Level-Kontrolle über `NSWindow` (Level, CollectionBehavior, Ignorieren von Maus-Events), die UIKit nicht vollständig bietet. SwiftUI dient als moderne Abstraktionsschicht über AppKit.

## Permissions & Security

Mouseless benötigt weitreichende Berechtigungen, da es das Verhalten des Nutzers überwacht und steuert.

### 1. Accessibility (Bedienungshilfen)
*   **Warum:** Notwendig für `CGEventTap` (Tastatur lesen) und `AXUIElement` (Bildschirm lesen).
*   **Implikation:** Ohne diese Berechtigung startet die App zwar, kann aber keine Events empfangen oder Fenster scannen.

### 2. App Sandbox (Deaktiviert)
*   **Status:** ❌ Muss deaktiviert sein.
*   **Grund:** Die App Sandbox isoliert Prozesse. Mouseless **muss** jedoch Inter-Process Communication (IPC) mit anderen Apps (Xcode, Chrome, Finder) betreiben, um deren Buttons und Links zu lesen. Mit aktiver Sandbox blockiert macOS jeden `AXUIElement`-Aufruf mit einem Permission Error.

### 3. Secure Input
*   **Limitation:** Wenn ein Passwortfeld Fokus hat (System oder Browser), aktiviert macOS "Secure Input".
*   **Folge:** `CGEventTap` wird vom System temporär deaktiviert. Mouseless kann in diesem Modus keine Tastatureingaben abfangen (Sicherheitsfeature von macOS).

## Project Structure

```text
mouseless/
├── App/                # Lifecycle, MenuBar Setup
├── Core/               # EventTap, MouseController logic
├── HintMode/           # Logic for scanning & displaying hints
│   ├── Scanner/        # AXUIElement recursion logic
│   └── UI/             # Overlay Windows
├── UI/                 # Settings, Debug Overlays
└── Resources/          # Assets, Plists
```

## Referenzen

*   [Quartz Event Services (CGEvent)](https://developer.apple.com/documentation/coregraphics/quartz_event_services)
*   [Accessibility API (AXUIElement)](https://developer.apple.com/documentation/applicationservices/axuielement_information)