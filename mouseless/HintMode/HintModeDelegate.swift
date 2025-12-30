//
//  HintModeDelegate.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import Cocoa

protocol HintModeDelegate: AnyObject {
    func hintModeDidSelectElement(at point: CGPoint)
    func hintModeDidCancel()
}

class HintModeController {
    weak var delegate: HintModeDelegate?
    
    private var overlayWindow: HintOverlayWindow?
    private var scanner = ConcurrentAccessibilityScanner() // Neuer Scanner
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []
    
    private(set) var isActive = false
    
    func handleBackspace() -> Bool {
        guard isActive, let matcher = matcher else { return false }
        
        matcher.removeLastChar()
        
        // UI mit dem neuen (kürzeren) String aktualisieren
        overlayWindow?.showHints(elements, typed: matcher.typedChars)
        
        print("🎯 Hint Backspace: Current buffer is '\(matcher.typedChars)'")
        return true
    }
    
    func handleChar(_ char: Character) -> Bool {
        guard isActive, let matcher = matcher else { return false }
        
        print("🎯 Hint Char received: \(char)")
        
        let result = matcher.addChar(char)
        
        switch result {
        case .partial(let remaining):
            // Update UI mit den verbleibenden Hints
            overlayWindow?.showHints(elements, typed: matcher.typedChars)
            
        case .exactMatch(let element):
            let point = element.centerPoint
            deactivate()
            delegate?.hintModeDidSelectElement(at: point)
            
        case .noMatch:
            // Sound abspielen oder kurz blinken? Hier: einfach Reset
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "")
        }
        
        return true
    }
    
    func activate() {
        print("🎯 Hint Mode activating...")
        isActive = true // Sofort blockieren, damit man nicht 2x drückt
        
        // Async Task starten
        Task {
            // UI Thread entlasten
            let scannedElements = await scanner.scanClickableElements()
            
            // Zurück auf Main Thread für UI Update
            await MainActor.run {
                guard self.isActive else { return } // Falls user schon ESC gedrückt hat
                
                self.elements = scannedElements
                
                if self.elements.isEmpty {
                    print("⚠️ No clickable elements found")
                    self.deactivate()
                    return
                }
                
                self.matcher = HintMatcher(elements: self.elements)
                self.overlayWindow = HintOverlayWindow()
                self.overlayWindow?.showHints(self.elements)
                
                print("🎯 Hint Mode active with \(self.elements.count) hints")
            }
        }
    }
    
    func handleKey(_ keyCode: UInt16) -> Bool {
        guard isActive, let matcher = matcher else { return false }
        
        // Escape cancels
        if keyCode == 0x35 {
            deactivate()
            delegate?.hintModeDidCancel()
            return true
        }
        
        // Get character
        guard let char = KeyBindings.character(for: keyCode) else {
            return false
        }
        
        print("🎯 Typed: \(char)")
        
        let result = matcher.addChar(char)
        
        switch result {
        case .partial(let remaining):
            print("🎯 Partial match, \(remaining.count) remaining")
            overlayWindow?.showHints(elements, typed: matcher.typedChars)
            
        case .exactMatch(let element):
            print("🎯 Exact match: \(element.hint)")
            let point = element.centerPoint
            deactivate()
            delegate?.hintModeDidSelectElement(at: point)
            
        case .noMatch:
            print("🎯 No match, resetting")
            matcher.reset()
            overlayWindow?.showHints(elements, typed: "")
        }
        
        return true
    }
    
    func deactivate() {
        overlayWindow?.dismiss()
        overlayWindow = nil
        matcher = nil
        elements = []
        isActive = false
        print("🎯 Hint Mode deactivated")
    }
}
