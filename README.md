# Mouseless for macOS

**Mouseless** ist eine native macOS Applikation, die es ermöglicht, das Betriebssystem vollständig ohne Maus zu steuern. Sie integriert sich nahtlos in macOS, nutzt native Accessibility APIs für maximale Performance und folgt der Vim-Philosophie für Navigation.

![Status](https://img.shields.io/badge/status-prototype-orange)
![Platform](https://img.shields.io/badge/platform-macOS_26+-lightgrey)
![Language](https://img.shields.io/badge/language-Swift_6-orange)
![Design](https://img.shields.io/badge/design-Liquid_Glass-blue)

## 🚀 Features

*   **Vim-Navigation:** Steuere den Cursor mit `H` `J` `K` `L`.
*   **Maus-Simulation:** Links-, Rechts-, und Doppelklick sowie Drag & Drop via Tastatur.
*   **Hint Mode:** Erkenne klickbare Elemente in jeder App und klicke sie per Tastenkombination (ähnlich wie Vimium).
*   **Grid Mode:** Zwei-Tasten-Navigation - Spalte wählen, Zelle wählen, klicken. Liquid Glass UI.
*   **Native Performance:** Geschrieben in Swift mit direkten CoreGraphics und Accessibility API Aufrufen.
*   **Kein Overhead:** Läuft als schlanker Agent in der Menu Bar.

## 🛠 Installation & Setup

### Voraussetzungen
*   macOS 26.0+ (für Liquid Glass UI)
*   Xcode 16+ (für Build)

### Build
1.  Repository klonen.
2.  `Mouseless.xcodeproj` in Xcode öffnen.
3.  **Wichtig:** Sicherstellen, dass **App Sandbox** im Target unter "Signing & Capabilities" **deaktiviert** ist.
4.  Build & Run (⌘R).

### Berechtigungen (Wichtig!)
Beim ersten Start fragt die App nach **Accessibility Permissions**.
1.  Klicke im Dialog auf "Open System Settings".
2.  Aktiviere den Toggle für `Mouseless`.
3.  Startet die App gegebenenfalls neu.

> **Note:** Wenn der Hint-Mode keine Elemente findet, setze die Berechtigungen zurück:
> `tccutil reset Accessibility com.yourname.mouseless`

## ⌨️ Default Keybindings

Aktivierung: Halte standardmäßig **⌥ Option** gedrückt. In Settings und Onboarding frei konfigurierbar mit **1 bis 3 Modifier-Tasten**.

| Taste | Aktion | Beschreibung |
|-------|--------|--------------|
| `H` / `Y` | Move Left | Cursor nach links |
| `J` / `U` | Move Down | Cursor nach unten |
| `K` / `I` | Move Up | Cursor nach oben |
| `L` / `O` | Move Right | Cursor nach rechts |
| `Shift` + `...` | Fast Move | Schnellere Bewegung |
| `Space` / `Q` | Click | Linksklick |
| `E` | Right Click | Rechtsklick |
| `D` | Toggle Drag | Startet/Beendet Dragging |
| **`F`** | **Hint Mode** | Zeigt Buchstaben auf klickbaren Elementen |
| **`G`** | **Grid Mode** | Öffnet das Liquid Glass Grid (2-Tasten Navigation) |
| `Esc` | Cancel | Bricht Hint/Grid Mode oder Dragging ab |

## 🗺 Roadmap

- [x] Basic Cursor Movement
- [x] Click & Scroll Events
- [x] Hint Mode (Async & Concurrent)
    - [x] Action Menu for EVERY POSSIBLE accessiblity Function within the current window -> We don't stop within menus, we DO support them! This will be a command pallete like in VSCode or Ghostty.
- [x] Grid Mode (Liquid Glass, Two-Key Selection)
- [ ] Multi-Monitor Support
- [x] UI für Keybinding-Konfiguration
- [x] Dependency Injection für Testability
- [x] Structured Logging (OSLog)
- [x] Checkbox - Start at Startup
- [ ] Remove Keybindings -> Deactibate Unneccessary features

## 📄 Documentation

*   [Architecture Overview](docs/ARCHITECTURE.md)
*   [Implementation Details](docs/IMPLEMENTATION.md)
