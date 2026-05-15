//
//  AccessibilityManager.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import ApplicationServices
import Cocoa

enum AccessibilityManager {
    static func checkAccess() -> Bool {
        let trusted = AXIsProcessTrusted()
        logInfo(.accessibility, "Trusted: \(trusted)")
        return trusted
    }

    static func requestAccess() {
        logInfo(.accessibility, "Requesting access...")
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let result = AXIsProcessTrustedWithOptions(options)
        logInfo(.accessibility, "Request result: \(result)")
    }

    static func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    static func openInputMonitoringSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_InputMonitoring"
        )
        else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @discardableResult
    static func observeAccessibilityChanges(handler: @escaping (Bool) -> Void) -> NSObjectProtocol {
        let center = DistributedNotificationCenter.default()
        // swiftlint:disable:next discarded_notification_center_observer
        return center.addObserver(
            forName: NSNotification.Name("com.apple.AXEnabledChanged"),
            object: nil,
            queue: .main
        ) { _ in
            handler(AXIsProcessTrusted())
        }
    }
}
