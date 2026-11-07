//
//  MenuBarView.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import SwiftUI

// MARK: - MenuBarView

struct MenuBarView: View {
    // MARK: - Internal

    let status: MenuBarStatus
    let onToggle: () -> Void
    let onShowSetup: () -> Void
    let onQuit: () -> Void

    @ObservedObject var settings = UserSettings.shared
    @ObservedObject var layoutMonitor = KeyboardLayoutMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let notice = settings.pendingActivationChangeNotice {
                ActivationChangeNoticeView(
                    notice: notice,
                    activation: settings.activationModifiers,
                    onDismiss: { settings.dismissActivationChangeNotice() },
                    onOpenSettings: {
                        settings.dismissActivationChangeNotice()
                        SettingsWindowManager.shared.showSettings()
                    }
                )
            }

            Divider()

            if status.showsSetupInsteadOfToggle {
                Text("Mouseless needs Accessibility access before it can respond to your keyboard.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                keyHints
            }

            Divider()

            HStack {
                Button(status.toggleTitle) {
                    if status.showsSetupInsteadOfToggle {
                        onShowSetup()
                    } else {
                        onToggle()
                    }
                }
                .disabled(!status.isToggleEnabled)

                Spacer()

                Button("Settings…") {
                    SettingsWindowManager.shared.showSettings()
                }

                Spacer()

                Button("Quit") {
                    onQuit()
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)

            Button("Setup Guide…", action: onShowSetup)
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 300)
    }

    // MARK: - Private

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Mouseless")
                    .font(.headline)
                Label(status.title, systemImage: status.badgeSymbolName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .symbolRenderingMode(.hierarchical)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(status.accessibilityLabel)

            Spacer()
        }
    }

    private var keyHints: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(MenuBarKeyHint.instruction(
                activation: settings.activationModifiers,
                tapShowsHints: settings.tapToShowHints && settings.hintModeEnabled
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(
                columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(MenuBarKeyHint.hints(keyLabel: settings.boundKeyLabel(for:))) { hint in
                    KeyHint(keys: hint.keys, label: hint.label)
                }
            }
            .font(.caption2)
        }
    }
}

// MARK: - KeyHint

struct KeyHint: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .monospaced()
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
            Text(label)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(keys)")
    }
}
