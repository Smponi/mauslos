//
//  mouselessApp.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

@main
struct MouselessApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}
