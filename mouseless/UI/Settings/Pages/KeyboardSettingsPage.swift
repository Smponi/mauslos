import SwiftUI

// MARK: - KeyboardSettingsPage

/// Every key binding of the command layer in one place, grouped by what the key does. Scroll keys moved here from
/// the old Scroll tab: changing keys is one task, wherever the action belongs.
struct KeyboardSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        SettingsPage(.keyboard) {
            Section {
                ActivationLegend(activation: store.activationModifiers)
            }

            Section {
                KeyRecorder(action: .moveUp, label: String(localized: "Up"))
                KeyRecorder(action: .moveDown, label: String(localized: "Down"))
                KeyRecorder(action: .moveLeft, label: String(localized: "Left"))
                KeyRecorder(action: .moveRight, label: String(localized: "Right"))
            } header: {
                Text(SettingID.keyMovement.title)
                    .setting(.keyMovement)
            } footer: {
                Text("Hold ⇧ while moving for fine control.")
            }

            Section {
                KeyRecorder(action: .click, label: String(localized: "Click"))
                KeyRecorder(action: .rightClick, label: String(localized: "Right Click"))
                KeyRecorder(action: .doubleClick, label: String(localized: "Double Click"))
            } header: {
                Text(SettingID.keyClicks.title)
                    .setting(.keyClicks)
            }

            Section {
                KeyRecorder(action: .hintMode, label: String(localized: "Hint Mode"))
                KeyRecorder(action: .gridMode, label: String(localized: "Grid Mode"))
                KeyRecorder(action: .actionMode, label: String(localized: "Action Palette"))
                KeyRecorder(action: .scrollMode, label: String(localized: "Scroll Mode"))
            } header: {
                Text(SettingID.keyModes.title)
                    .setting(.keyModes)
            }

            Section {
                // Scroll Mode semantics: `.scrollDown` posts toward the top, hence the swapped labels
                // (docs/architecture/scroll-mode.md).
                KeyRecorder(action: .scrollDown, label: String(localized: "Scroll Up"))
                KeyRecorder(action: .scrollUp, label: String(localized: "Scroll Down"))
                KeyRecorder(action: .scrollLeft, label: String(localized: "Scroll Left"))
                KeyRecorder(action: .scrollRight, label: String(localized: "Scroll Right"))
            } header: {
                Text(SettingID.keyScrolling.title)
                    .setting(.keyScrolling)
            } footer: {
                Text("Scroll Up moves toward the top of the page. Hold a key to keep scrolling.")
            }

            Section {
                KeyRecorder(action: .dragToggle, label: String(localized: "Toggle Drag"))
                KeyRecorder(action: .hintModeDrag, label: String(localized: "Hint Mode (Drag)"))
                KeyRecorder(action: .gridModeDrag, label: String(localized: "Grid Mode (Drag)"))
            } header: {
                Text(SettingID.keyDrag.title)
                    .setting(.keyDrag)
            } footer: {
                Text(
                    "Drag modes: pick what to move, then where it goes — Mouseless drags it there. Toggle Drag holds the button at the pointer until you press it again."
                )
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
}

// MARK: - ActivationLegend

/// "Hold [⌥ right] + key" with real key caps, so the page reads as a keyboard, not a table.
private struct ActivationLegend: View {
    let activation: ActivationModifierSet

    var body: some View {
        HStack(spacing: 8) {
            Text("Hold")
            HStack(spacing: 4) {
                ActivationKeyCaps(activation: activation)
            }
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            KeyCap(label: String(localized: "key"))
            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Hold \(activation.displaySymbols) and press a key"))
        Text("""
        A key belongs to one action; an action can have several keys. ⚠︎ marks keys that would type a character \
        instead with this activation.
        """)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
