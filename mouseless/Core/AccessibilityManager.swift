//
//  AccessibilityManager.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa
import ApplicationServices

enum AccessibilityManager {
    static func checkAccess() -> Bool {
        let trusted = AXIsProcessTrusted()
        print("🔐 Accessibility trusted: \(trusted)")
        return trusted
    }
    
    static func requestAccess() {
        print("🔐 Requesting accessibility access...")
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let result = AXIsProcessTrustedWithOptions(options)
        print("🔐 Request result: \(result)")
    }
    
    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
