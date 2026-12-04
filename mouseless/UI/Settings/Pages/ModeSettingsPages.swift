import SwiftUI

// MARK: - GridSettingsPage

struct GridSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.grid, isOn: $store.gridModeEnabled) {
            Section {
                GridPreview()
                VStack(alignment: .leading, spacing: 6) {
                    GridStep(number: 1, text: String(localized: "Press a home-row key to pick a column."))
                    GridStep(
                        number: 2,
                        text: String(localized: "Press any letter key to pick a cell — the pointer jumps there.")
                    )
                    GridStep(
                        number: 3,
                        text: String(
                            localized: "Press a key for a finer spot, or Space or Return to click where the pointer is."
                        )
                    )
                    GridStep(
                        number: 4,
                        text: String(localized: "Fine-tune with the movement keys. Press Space again to double-click.")
                    )
                }
                .padding(.vertical, 2)
            } header: {
                Text("How It Works")
            }

            Section {
                Picker(selection: $store.gridRightClickModifier) {
                    ForEach(ModifierKey.allCases) { modifier in
                        Text(modifier.localizedLabel).tag(modifier)
                    }
                } label: {
                    Text(SettingID.gridRightClick.title)
                    Text(
                        "Hold it while you press Space, Return or a position key to right-click instead. ⌘ is passed to the click."
                    )
                }
                .setting(.gridRightClick)
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
}

// MARK: - GridStep

private struct GridStep: View {
    let number: Int
    let text: String

    var body: some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "\(number).circle.fill")
                .foregroundStyle(.teal)
        }
    }
}

// MARK: - GridPreview

/// The overlay's first step in miniature: hairline columns, each with its key, the middle band's keys solid.
private struct GridPreview: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<GridKeyMapping.columnKeyCodes.count, id: \.self) { column in
                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { band in
                        Text(GridKeyMapping.columnCharacter(column))
                            .font(.system(size: band == 1 ? 13 : 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(band == 1 ? 1 : 0.8))
                            .frame(minWidth: band == 1 ? 24 : 18, minHeight: band == 1 ? 24 : 18)
                            .background(
                                .black.opacity(band == 1 ? 0.8 : 0.45),
                                in: RoundedRectangle(cornerRadius: band == 1 ? 6 : 4, style: .continuous)
                            )
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .overlay(alignment: .trailing) {
                    if column < GridKeyMapping.columnKeyCodes.count - 1 {
                        Rectangle().fill(.white.opacity(0.25)).frame(width: 1)
                    }
                }
            }
        }
        .background(
            LinearGradient(
                colors: [.indigo.opacity(0.55), .teal.opacity(0.45)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Preview: ten columns, one per home-row key"))
    }
}

// MARK: - ActionSettingsPage

struct ActionSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.actions, isOn: $store.actionModeEnabled) {
            Section {
                Toggle(isOn: $store.actionModeShowHintLabels) {
                    Text(SettingID.actionHintLabels.title)
                    Text("Labels mark each result on screen, so you can also pick it by typing its label.")
                }
                .setting(.actionHintLabels)

                Toggle(isOn: $store.actionModeIncludeMenuBar) {
                    Text(SettingID.actionMenuBar.title)
                    Text("Search the frontmost app’s menus too, not only what is visible in its window.")
                }
                .setting(.actionMenuBar)

                Toggle(isOn: $store.actionModeIncludeSystemMenu) {
                    Text(SettingID.actionSystemMenu.title)
                    Text("Adds Apple menu items such as About This Mac and System Settings.")
                }
                .disabled(!store.actionModeIncludeMenuBar)
                .setting(.actionSystemMenu)
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
}

// MARK: - ScrollSettingsPage

/// Scroll Mode and scroll-key speed. The keys themselves are on the Keys page.
struct ScrollSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.scrolling, isOn: $store.scrollModeEnabled) {
            Section {
                LabeledContent {
                    HStack {
                        Slider(value: $store.scrollSpeed, in: 1...20, step: 1) {
                            Text(SettingID.scrollSpeed.title)
                        } minimumValueLabel: {
                            Text("Slow")
                        } maximumValueLabel: {
                            Text("Fast")
                        }
                        .labelsHidden()
                        .frame(minWidth: 180, maxWidth: 260)
                    }
                } label: {
                    Text(SettingID.scrollSpeed.title)
                    Text("Speed of a single scroll key press.")
                }
                .setting(.scrollSpeed)
                .accessibilityValue(Text("\(Int(store.scrollSpeed))"))

                Toggle(isOn: $store.scrollAcceleration) {
                    Text(SettingID.scrollAcceleration.title)
                    Text("After a short hold, scrolling ramps up over about two seconds.")
                }
                .setting(.scrollAcceleration)

                if store.scrollAcceleration {
                    LabeledContent {
                        HStack {
                            Slider(value: $store.scrollAccelerationMax, in: 1.0...5.0, step: 0.5) {
                                Text(SettingID.scrollMaxSpeed.title)
                            }
                            .labelsHidden()
                            .frame(minWidth: 140, maxWidth: 220)
                            ValueLabel(text: multiplier)
                        }
                    } label: {
                        Text(SettingID.scrollMaxSpeed.title)
                        Text("How much faster than a single press scrolling can get.")
                    }
                    .setting(.scrollMaxSpeed)
                    .accessibilityValue(multiplier)
                }
            } header: {
                Text("Scroll Keys")
            } footer: {
                Text("Change which keys scroll on the Keys page.")
            }

            Section {
                Toggle(isOn: $store.animationsEnabled) {
                    Text(SettingID.animations.title)
                    Text("Fades the frame around the chosen scroll area in and out.")
                }
                .setting(.animations)
            } header: {
                Text("Scroll Mode")
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store

    private var multiplier: String {
        String(format: "%.1f×", store.scrollAccelerationMax)
    }
}

// MARK: - ModifierKey + localizedLabel

extension ModifierKey {
    /// "⇧ Shift" in the user's language.
    var localizedLabel: String {
        switch self {
        case .option: String(localized: "⌥ Option")
        case .command: String(localized: "⌘ Command")
        case .control: String(localized: "⌃ Control")
        case .shift: String(localized: "⇧ Shift")
        }
    }
}
