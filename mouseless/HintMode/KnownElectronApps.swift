//
//  KnownElectronApps.swift
//  mouseless
//
//  Fast path for known Electron apps - avoids deep WebArea search
//

import Foundation

enum KnownElectronApps {
    static let bundleIDs: Set = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "md.obsidian",
        "com.tinyspeck.slackmacgap", // Slack
        "com.hnc.Discord",
        "notion.id",
        "com.figma.Desktop",
        "com.spotify.client",
        "com.linear",
        "com.github.GitHubClient",
        "com.1password.1password", // 1Password 8
        "com.bitwarden.desktop",
        "com.todoist.mac.Todoist",
        "com.postmanlabs.mac",
        "com.loom.desktop",
    ]

    static func isKnown(_ bundleID: String?) -> Bool {
        guard let id = bundleID else {
            return false
        }
        return bundleIDs.contains(id)
    }
}
