import AppKit
import SwiftUI

// MARK: - OnboardingPermissionStep

struct OnboardingPermissionStep: View {
    // MARK: - Internal

    let permissionFlow: PermissionFlow

    var body: some View {
        VStack(spacing: 20) {
            OnboardingStepHeader(
                symbolName: "accessibility",
                title: "Allow Accessibility Access",
                subtitle: """
                Mouseless reads the buttons on screen and clicks them for you. \
                macOS asks for your approval first. Nothing leaves your Mac.
                """,
                compact: true
            )

            if AccessibilityManager.isRunningFromAppTranslocation || !AccessibilityManager.isRunningFromApplications {
                InstallLocationWarning()
            }

            switch permissionFlow.stage {
            case .needsAccessibility:
                instructions
            case .starting:
                StatusRow(symbolName: nil, text: "Starting Mouseless…")
            case .ready:
                StatusRow(symbolName: "checkmark.circle.fill", text: "Access granted — Mouseless is running.")
            case .eventTapUnavailable:
                EventTapHelp()
            }
        }
    }

    // MARK: - Private

    private var instructions: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    NumberedStep(number: 1, text: "Open Privacy & Security › Accessibility.")
                    Button("Open System Settings") {
                        AccessibilityManager.openAccessibilitySettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.leading, 32)
                    NumberedStep(number: 2, text: "Turn on Mouseless, or drag the tile into the list.")
                    NumberedStep(number: 3, text: "Come back here. Mouseless starts on its own — no restart.")
                }
                .frame(maxWidth: 320, alignment: .leading)

                VStack(spacing: 6) {
                    DraggableAppTile(fileURL: AccessibilityManager.appBundleURL)
                    Button("Show in Finder") {
                        AccessibilityManager.revealAppInFinder()
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
            }

            StatusRow(symbolName: nil, text: "Waiting for access…")
        }
    }
}

// MARK: - StatusRow

private struct StatusRow: View {
    let symbolName: String?
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 8) {
            if let symbolName {
                Image(systemName: symbolName)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - NumberedStep

private struct NumberedStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number, format: .number)
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 22, height: 22)
                .background(.quaternary, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - InstallLocationWarning

private struct InstallLocationWarning: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Move Mouseless to Applications first")
                    .font(.callout.weight(.semibold))
                Text("""
                Downloaded apps can run from a temporary location. \
                Grant access to the copy in Applications, then open that copy.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .padding(10)
        .frame(maxWidth: 540, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - EventTapHelp

/// Shown only when Accessibility is trusted but the keyboard tap still cannot be created.
private struct EventTapHelp: View {
    // MARK: - Internal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Accessibility is on, but macOS still blocks keyboard input", systemImage: "keyboard")
                .font(.headline)
            NumberedStep(number: 1, text: "Open Input Monitoring and turn on Mouseless.")
            NumberedStep(number: 2, text: "If Mouseless is already listed, remove it with − and add it again.")
            NumberedStep(number: 3, text: "Still stuck? Reset the permission in Terminal, then grant it again:")
            HStack {
                Text(resetCommand)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(resetCommand, forType: .string)
                }
                .labelStyle(.iconOnly)
                .help("Copy command")
                .accessibilityLabel("Copy Terminal command")
            }
            HStack(spacing: 12) {
                Button("Open Input Monitoring") {
                    AccessibilityManager.openInputMonitoringSettings()
                }
                .buttonStyle(.borderedProminent)
                Button("Open Accessibility") {
                    AccessibilityManager.openAccessibilitySettings()
                }
            }
            .controlSize(.large)
            Text("Mouseless keeps retrying and starts as soon as macOS allows it.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    // MARK: - Private

    private var resetCommand: String {
        "tccutil reset Accessibility \(Bundle.main.bundleIdentifier ?? "com.phil.mouseless")"
    }
}

// MARK: - DraggableAppTile

private struct DraggableAppTile: View {
    let fileURL: URL

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)

            Text(fileURL.deletingPathExtension().lastPathComponent)
                .font(.headline)

            Text("Drag into the list")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 160, height: 132)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
        .onDrag {
            NSItemProvider(contentsOf: fileURL) ?? NSItemProvider(object: fileURL.path as NSString)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Drag this into the Accessibility list in System Settings.")
    }
}
