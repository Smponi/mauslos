import SwiftUI

// MARK: - GridSettingsView

struct GridSettingsView: View {
    @ObservedObject var settings = UserSettings.shared

    var body: some View {
        Form {
            Section("How It Works") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Press column key (home row) to select column")
                    Text("2. Press cell key to select cell & move cursor")
                    Text("3. Press key for fine position, or Space/Enter for center click")
                    Text("4. Use movement keys to fine-tune cursor position")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Section("Right-Click Modifier") {
                Picker("Hold to right-click", selection: $settings.gridRightClickModifierRaw) {
                    ForEach(ModifierKey.allCases) { mod in
                        Text(mod.label).tag(mod.rawValue)
                    }
                }

                Text("Hold this modifier when pressing Space/Enter or a position key to perform a right-click instead.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Column Keys (Home Row)") {
                HStack(spacing: 4) {
                    ForEach(0..<10, id: \.self) { col in
                        VStack(spacing: 2) {
                            Text(GridKeyMapping.columnCharacter(col))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                            Text("\(col + 1)")
                                .font(.system(size: 8))
                                .foregroundColor(.secondary)
                        }
                        .frame(width: 28, height: 32)
                        .background(GridColors.columnBaseColors[col].opacity(0.3))
                        .cornerRadius(4)
                    }
                }
            }

            Section("Cell Keys (All 3 Rows)") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(0..<10, id: \.self) { col in
                            Text(GridKeyMapping.cellCharacter(col))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 1-10")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 4) {
                        ForEach(10..<20, id: \.self) { idx in
                            Text(GridKeyMapping.cellCharacter(idx))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 11-20")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 4) {
                        ForEach(20..<30, id: \.self) { idx in
                            Text(GridKeyMapping.cellCharacter(idx))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .frame(width: 22, height: 18)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Text("← Rows 21-30")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
