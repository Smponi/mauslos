//
//  MenuBarView.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

struct MenuBarView: View {
    let isEnabled: Bool
    let onToggle: () -> Void
    let onQuit: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "cursorarrow.motionlines")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                
                VStack(alignment: .leading) {
                    Text("Mouseless")
                        .font(.headline)
                    Text(isEnabled ? "Active" : "Disabled")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Circle()
                    .fill(isEnabled ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
            }
            
            Divider()
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Hold ⌥ Option to activate")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 16) {
                    KeyHint(keys: "H J K L", label: "Move")
                    KeyHint(keys: "Space", label: "Click")
                }
                .font(.caption2)
            }
            
            Divider()
            
            HStack {
                Button(isEnabled ? "Disable" : "Enable") {
                    onToggle()
                }
                
                Spacer()
                
                Button("Quit") {
                    onQuit()
                }
            }
            .buttonStyle(.plain)
            .foregroundColor(.accentColor)
        }
        .padding()
    }
}

struct KeyHint: View {
    let keys: String
    let label: String
    
    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.2))
                .cornerRadius(3)
            Text(label)
                .foregroundColor(.secondary)
        }
    }
}
