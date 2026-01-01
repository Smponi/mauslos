# Mouseless for macOS

**Mouseless** ist eine native macOS Applikation, die es ermöglicht, das Betriebssystem vollständig ohne Maus zu steuern. Sie integriert sich nahtlos in macOS, nutzt native Accessibility APIs für maximale Performance und folgt der Vim-Philosophie für Navigation.

![Status](https://img.shields.io/badge/status-prototype-orange)
![Platform](https://img.shields.io/badge/platform-macOS-lightgrey)
![Language](https://img.shields.io/badge/language-Swift_5-orange)

## 🚀 Features

*   **Vim-Navigation:** Steuere den Cursor mit `H` `J` `K` `L`.
*   **Maus-Simulation:** Links-, Rechts-, und Doppelklick sowie Drag & Drop via Tastatur.
*   **Hint Mode:** Erkenne klickbare Elemente in jeder App und klicke sie per Tastenkombination (ähnlich wie Vimium).
*   **Native Performance:** Geschrieben in Swift mit direkten CoreGraphics und Accessibility API Aufrufen.
*   **Kein Overhead:** Läuft als schlanker Agent in der Menu Bar.

## 🛠 Installation & Setup

### Voraussetzungen
*   macOS 13.0+
*   Xcode 15+ (für Build)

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

Aktivierung: Halte **⌥ Option** (konfigurierbar) gedrückt.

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
| `Esc` | Cancel | Bricht Hint Mode oder Dragging ab |

## 🗺 Roadmap

- [x] Basic Cursor Movement
- [x] Click & Scroll Events
- [x] Hint Mode (Async & Concurrent)
- [ ] Multi-Monitor Support
- [X] UI für Keybinding-Konfiguration
- [ ] Grid-Mode (Präzise Bewegung der maus zu einer spezifischen zelle -> Maus muss nicht bewegt werden sondern die identifier der zelle eingegeben werden. Danach springt die maus dahin.)

## 📄 Documentation

*   [Architecture Overview](docs/ARCHITECTURE.md)
*   [Implementation Details](docs/IMPLEMENTATION.md)
