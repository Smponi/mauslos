//
//  Notifications.swift
//  mouseless
//

import Foundation

extension Notification.Name {
    // Settings changes
    static let debugOverlaySettingChanged = Notification.Name("debugOverlaySettingChanged")
    static let vimSettingsChanged = Notification.Name("vimSettingsChanged")

    // VIM mode state
    static let vimModeStateChanged = Notification.Name("vimModeStateChanged")
    static let vimLeaderSequenceUpdated = Notification.Name("vimLeaderSequenceUpdated")

    /// Posted right before a hint selection clicks its target. Local only; the setup guide uses it to confirm
    /// that the practice click came from a hint and not from the mouse.
    static let hintTargetSelected = Notification.Name("hintTargetSelected")
}

// MARK: - SettingsNotification

enum SettingsNotification {
    static func postVIMSettingsChanged() {
        NotificationCenter.default.post(name: .vimSettingsChanged, object: nil)
    }

    static func postDebugOverlayChanged() {
        NotificationCenter.default.post(name: .debugOverlaySettingChanged, object: nil)
    }
}
