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
    private var scanner = AccessibilityScanner()
    private var matcher: HintMatcher?
    private var elements: [HintableElement] = []
    
    private(set) var isActive = false
    
    func activate() {
        print("🎯 Hint Mode activating...")
        
        elements = scanner.scanClickableElements()
        
        guard !elements.isEmpty else {
            print("⚠️ No clickable elements found")
            return
        }
        
        matcher = HintMatcher(elements: elements)
        overlayWindow = HintOverlayWindow()
        overlayWindow?.showHints(elements)
        isActive = true
        
        print("🎯 Hint Mode active with \(elements.count) hints")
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