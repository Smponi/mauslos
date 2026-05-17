import ApplicationServices
import Cocoa

// MARK: - ConcurrentAccessibilityScanner + PostProcess

extension ConcurrentAccessibilityScanner {
    func postProcess(elements: [HintableElement]) -> [HintableElement] {
        // 1. Pre-compute quality scores (NO AX calls here - description already extracted)
        struct ScoredElement {
            let element: HintableElement
            let hasGoodDesc: Bool
            let area: CGFloat
        }

        let scored = elements.map { el -> ScoredElement in
            let hasGoodDesc = (el.description?.count ?? 0) >= 3
            let area = el.frame.width * el.frame.height
            return ScoredElement(element: el, hasGoodDesc: hasGoodDesc, area: area)
        }

        // 2. Sort: good descriptions first, then smaller elements
        let sorted = scored.sorted { a, b in
            if a.hasGoodDesc != b.hasGoodDesc {
                return a.hasGoodDesc
            }
            return a.area < b.area
        }

        // 3. Spatial hash deduplication - O(n) instead of O(n²)
        // Grid cell size of 15px - elements in same/adjacent cells are potential duplicates
        let cellSize: CGFloat = 15
        var grid: [Int: Int] = [:] // grid key -> index in unique array
        var unique: [HintableElement] = []

        func gridKey(for point: CGPoint) -> Int {
            let x = Int(point.x / cellSize)
            let y = Int(point.y / cellSize)
            return x &* 73_856_093 ^ y &* 19_349_663 // Spatial hash
        }

        for scored in sorted {
            let el = scored.element
            let key = gridKey(for: el.centerPoint)

            // Check this cell and adjacent cells
            var isDuplicate = false
            for dx in -1...1 {
                for dy in -1...1 {
                    let neighborKey = key &+ dx &* 73_856_093 &+ dy &* 19_349_663
                    if let existingIdx = grid[neighborKey] {
                        let existing = unique[existingIdx]
                        // Quick center distance check
                        let dist = abs(existing.frame.midX - el.frame.midX) +
                            abs(existing.frame.midY - el.frame.midY)
                        if dist < 15 {
                            isDuplicate = true
                            // Replace if new one has better description
                            if scored.hasGoodDesc && (existing.description?.count ?? 0) < 3 {
                                unique[existingIdx] = el
                            }
                            break
                        }
                    }
                }
                if isDuplicate {
                    break
                }
            }

            if !isDuplicate {
                grid[key] = unique.count
                unique.append(el)
            }
        }

        // 4. Generate hints
        let hints = generateHints(count: unique.count)
        return zip(unique, hints).map { el, hint in
            var newEl = el
            newEl.hint = hint
            return newEl
        }
    }

    func getFrame(of element: AXUIElement) -> CGRect? {
        var posVal: CGPoint = .zero
        var sizeVal: CGSize = .zero

        // Try AXFrame first (some Chromium elements use this)
        var frameRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXFrame" as CFString, &frameRef) == .success,
           let frameRef, CFGetTypeID(frameRef) == AXValueGetTypeID() {
            var rect: CGRect = .zero
            // swiftlint:disable:next force_cast
            if AXValueGetValue(frameRef as! AXValue, .cgRect, &rect) {
                return rect
            }
        }

        // Fallback to AXPosition + AXSize
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?

        AXUIElementCopyAttributeValue(element, kAXPosition, &posRef)
        AXUIElementCopyAttributeValue(element, kAXSize, &sizeRef)

        guard let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        AXValueGetValue(posRef as! AXValue, .cgPoint, &posVal)

        guard let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &sizeVal)

        return CGRect(origin: posVal, size: sizeVal)
    }

    func isOnScreen(_ frame: CGRect) -> Bool {
        ScreenGeometry.intersectsAnyAccessibilityScreen(frame)
    }

    /// Enables accessibility for Electron/Chromium apps and browsers.
    /// - Electron/Chromium: AXManualAccessibility (builds AX tree)
    /// - Firefox/Safari: AXEnhancedUserInterface (exposes web content)
    /// See: https://www.electronjs.org/docs/latest/tutorial/accessibility
    func enableAccessibilityForElectronIfNeeded(app: NSRunningApplication, element: AXUIElement) {
        let pid = app.processIdentifier

        // Skip if already tried for this process
        guard !Self.enabledApps.contains(pid) else {
            return
        }

        // Check if Electron support is enabled in settings
        guard settings.electronAccessibilityEnabled else {
            return
        }

        // Mark as tried (regardless of outcome)
        Self.enabledApps.insert(pid)
        let bundleID = app.bundleIdentifier ?? "unknown"

        // AXManualAccessibility — Electron/Chromium apps
        let manualResult = AXUIElementSetAttributeValue(
            element,
            "AXManualAccessibility" as CFString,
            true as CFTypeRef
        )
        if manualResult == .success {
            logDebug(.accessibility, "AXManualAccessibility set for \(bundleID)")
        }

        // AXEnhancedUserInterface — Firefox, Safari, and other browsers
        let enhancedResult = AXUIElementSetAttributeValue(
            element,
            "AXEnhancedUserInterface" as CFString,
            true as CFTypeRef
        )
        if enhancedResult == .success {
            logDebug(.accessibility, "AXEnhancedUserInterface set for \(bundleID)")
        }
    }

    func generateHints(count: Int) -> [String] {
        let userChars = settings.hintCharacters
        logDebug(.accessibility, "Hint chars: \(userChars)")
        let baseChars = Array(userChars.isEmpty ? "asdfghjkl" : userChars.lowercased())
        // Das wird verwendet, um zu verhindern, dass bspw nur A angezeigt wird, wenn es auch af label gibt. So kann man
        // das label a nicht klicken.
        let countForHints = baseChars.count

        // Wenn count <= L -> Länge 1
        // Wenn count <= L * L -> Länge 2
        // Wenn count <= L * L * L -> Länge 3
        let neccessaryLetters =
            if count > (countForHints * countForHints) {
                3
            } else if count > countForHints {
                2
            } else {
                1
            }
        logDebug(.accessibility, "Neccessary characters: \(neccessaryLetters)")

        var hints: [String] = []

        if neccessaryLetters == 1 {
            for c in baseChars {
                hints.append(String(c))
                if hints.count >= count {
                    return hints
                }
            }
        } else if neccessaryLetters == 2 {
            for c1 in baseChars {
                for c2 in baseChars {
                    hints.append("\(c1)\(c2)")
                    if hints.count >= count {
                        return hints
                    }
                }
            }
        } else {
            // Für extrem viele Elemente (n=3)
            for c1 in baseChars {
                for c2 in baseChars {
                    for c3 in baseChars {
                        hints.append("\(c1)\(c2)\(c3)")
                        if hints.count >= count {
                            return hints
                        }
                    }
                }
            }
        }

        return hints
    }
}
