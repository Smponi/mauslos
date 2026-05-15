//
//  HintModeDelegate.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa

// MARK: - HintModeDelegate

protocol HintModeDelegate: AnyObject {
    /// Called when cursor should move to element position (no click yet)
    func hintModeDidMoveCursor(to point: CGPoint)

    /// Called when element is selected and click should be performed
    func hintModeDidSelectElement(at point: CGPoint)

    /// Called when hint mode is cancelled (ESC pressed)
    func hintModeDidCancel()

    // MARK: - Drag Operations

    /// Called when drag should start (mouseDown at current position)
    func hintModeDidStartDrag()

    /// Called when drag should complete (move to point, then mouseUp)
    func hintModeDidCompleteDrag(at point: CGPoint)

    /// Called when drag is cancelled (mouseUp at current position)
    func hintModeDidCancelDrag()
}

// MARK: - HintModeController

class HintModeController: HintModeControlling {
    // MARK: - Lifecycle

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
    }

    // MARK: - Internal

    weak var delegate: HintModeDelegate?

    private(set) var isActive = false
    private(set) var isDragMode = false // True when started via drag hotkey

    // MARK: - Public Interface

    func handleBackspace() -> Bool {
        guard isActive, let matcher else {
            return false
        }

        if matcher.typedChars.isEmpty {
            return false
        }

        matcher.removeLastChar()
        overlayWindow?.showHints(elements, typed: matcher.typedChars, hintLabelScale: CGFloat(settings.hintLabelScale))
        logDebug(.hintMode, "Backspace: buffer='\(matcher.typedChars)'")
        return true
    }

    func handleChar(_ char: Character) -> Bool {
        guard isActive, let matcher else {
            return false
        }

        logDebug(.hintMode, "Char: \(char)")

        let result = matcher.addChar(char)

        switch result {
        case .partial:
            overlayWindow?.showHints(
                elements,
                typed: matcher.typedChars,
                hintLabelScale: CGFloat(settings.hintLabelScale)
            )

        case let .exactMatch(element):
            logInfo(.hintMode, "Element selected: \(element.hint) at \(element.centerPoint)")

            if isDragMode {
                // In drag mode: move cursor + drop (mouseUp)
                let point = element.centerPoint
                let wasInDragMode = isDragMode
                isDragMode = false // Clear before deactivate
                deactivate()
                delegate?.hintModeDidMoveCursor(to: point)
                if wasInDragMode {
                    delegate?.hintModeDidCompleteDrag(at: point)
                }
                logInfo(.hintMode, "Drag completed at \(element.hint)")
            } else {
                // Normal mode: move cursor + click
                let point = element.centerPoint
                deactivate()
                delegate?.hintModeDidSelectElement(at: point)
            }

        case .noMatch:
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "", hintLabelScale: CGFloat(settings.hintLabelScale))
        }

        return true
    }

    /// Handle action key (Space/Enter) - not used in simplified flow
    func handleActionKey() -> Bool {
        // In simplified flow, action happens automatically on exact match
        false
    }

    func activate(inDragMode: Bool = false) {
        logInfo(.hintMode, "Activating\(inDragMode ? " (drag mode)" : "")")

        // Clean up any existing overlay first
        overlayWindow?.dismiss()
        overlayWindow = nil

        isActive = true
        isDragMode = inDragMode

        // In drag mode, mouseDown has already happened at current cursor
        if inDragMode {
            delegate?.hintModeDidStartDrag()
        }

        // Try cache first for instant response
        let cachedElements = HintCacheManager.shared.getCachedElements()
        if !cachedElements.isEmpty {
            showElements(cachedElements)
            // Trigger background refresh for next time
            HintCacheManager.shared.invalidateCache()
            return
        }

        // No cache - scan now
        Task {
            let scannedElements = await scanner.scanClickableElements()

            await MainActor.run {
                guard self.isActive else {
                    return
                }
                self.showElements(scannedElements)
            }
        }
    }

    func handleKey(_ keyCode: UInt16) -> Bool {
        guard isActive else {
            return false
        }

        // Escape cancels
        if keyCode == 0x35 {
            deactivate()
            delegate?.hintModeDidCancel()
            return true
        }

        // Backspace
        if keyCode == 0x33 {
            return handleBackspace()
        }

        // Get character for hint matching
        guard let char = KeyBindings.character(for: keyCode) else {
            return false
        }

        return handleChar(char)
    }

    func deactivate() {
        logInfo(.hintMode, "Deactivating")

        // Cancel any ongoing drag
        if isDragMode {
            delegate?.hintModeDidCancelDrag()
        }

        if Thread.isMainThread {
            performDeactivation()
        } else {
            DispatchQueue.main.sync {
                performDeactivation()
            }
        }
    }

    // MARK: - Private

    private let settings: SettingsProviding

    private var overlayWindow: HintOverlayWindow?
    private var scanner = ConcurrentAccessibilityScanner()
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []

    private func showElements(_ scannedElements: [HintableElement]) {
        elements = scannedElements

        if elements.isEmpty {
            logWarn(.hintMode, "No clickable elements found")
            deactivate()
            return
        }

        matcher = HintMatcher(elements: elements)
        overlayWindow = HintOverlayWindow()
        overlayWindow?.showHints(elements, hintLabelScale: CGFloat(settings.hintLabelScale))

        logInfo(.hintMode, "Active: \(elements.count) hints")
    }

    private func performDeactivation() {
        if let window = overlayWindow {
            logInfo(.hintMode, "performDeactivation: dismissing window")
            window.dismiss()
        } else {
            logWarn(.hintMode, "performDeactivation: overlayWindow is nil!")
        }
        overlayWindow = nil

        matcher = nil
        elements = []
        isActive = false
        isDragMode = false

        logInfo(.hintMode, "Deactivated")
    }
}
