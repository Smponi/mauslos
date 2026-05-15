//
//  SettingsView.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

// MARK: - SettingsView

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gear") }
            KeybindingsSettingsView()
                .tabItem { Label("Controls", systemImage: "keyboard") }
            GridSettingsView()
                .tabItem { Label("Grid", systemImage: "square.grid.3x3") }
            ClickActionsSettingsView()
                .tabItem { Label("Clicks", systemImage: "cursorarrow.click") }
            ScrollSettingsView()
                .tabItem { Label("Scroll", systemImage: "scroll") }
            VIMModeSettingsView()
                .tabItem { Label("VIM", systemImage: "character.cursor.ibeam") }
        }
        .frame(width: 600, height: 550)
        .padding()
    }
}
