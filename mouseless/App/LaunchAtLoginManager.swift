//
//  LaunchAtLoginManager.swift
//  mouseless
//

import ServiceManagement

enum LaunchAtLoginManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logError(.settings, "Failed to \(enabled ? "enable" : "disable") launch at login: \(error)")
        }
    }
}
