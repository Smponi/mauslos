//
//  AccessibilityManager.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import ApplicationServices
import Cocoa

enum AccessibilityManager {
    static var appBundleURL: URL {
        Bundle.main.bundleURL
    }

    static var isRunningFromApplications: Bool {
        let path = appBundleURL.standardizedFileURL.path
        return path.hasPrefix("/Applications/") || path.hasPrefix("\(NSHomeDirectory())/Applications/")
    }

    static var isRunningFromAppTranslocation: Bool {
        appBundleURL.standardizedFileURL.path.contains("/AppTranslocation/")
    }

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
        requestAccess()
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    static func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([appBundleURL])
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
