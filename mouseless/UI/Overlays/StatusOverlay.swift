import Cocoa
import SwiftUI

// MARK: - OverlayStateObject

/// Observable state for StatusOverlay - enables efficient SwiftUI updates
@Observable
final class OverlayStateObject {
    var isActive = false
    var lastAction = "None"
    var lastKeyCode: UInt16 = 0
    var cursorPosition = CGPoint.zero
}

// MARK: - StatusOverlay

class StatusOverlay {
    // MARK: - Internal

    func setActive(_ active: Bool) {
        stateObject.isActive = active
        stateObject.cursorPosition = MouseController.shared.currentPosition.cgPoint

        if active {
            showWindow()
        }
    }

    func logAction(_ action: String, keyCode: UInt16) {
        stateObject.lastAction = action
        stateObject.lastKeyCode = keyCode
        stateObject.cursorPosition = MouseController.shared.currentPosition.cgPoint
        // @Observable triggers SwiftUI update automatically - no view recreation needed
    }

    func hide() {
        window?.orderOut(nil)
    }

    // MARK: - Private

    private var window: NSWindow?
    private var hostingView: NSHostingView<DebugOverlayView>?
    private let stateObject = OverlayStateObject()

    private func showWindow() {
        if window == nil {
            createWindow()
        }
        window?.orderFrontRegardless()
    }

    private func createWindow() {
        let size = CGSize(width: 250, height: 100)
        guard let screen = ScreenGeometry.activeScreen() ?? ScreenGeometry.primaryScreen() else {
            return
        }

        let origin = CGPoint(
            x: screen.frame.maxX - size.width - 20,
            y: screen.frame.maxY - size.height - 60
        )

        let window = NSWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Create hosting view once - SwiftUI updates via @Observable
        let view = DebugOverlayView(stateObject: stateObject)
        hostingView = NSHostingView(rootView: view)
        window.contentView = hostingView

        self.window = window
    }
}

// MARK: - DebugOverlayView

struct DebugOverlayView: View {
    @Bindable var stateObject: OverlayStateObject

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header with pulsing status dot
            HStack(spacing: 8) {
                Circle()
                    .fill(stateObject.isActive ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                    .shadow(
                        color: (stateObject.isActive ? Color.green : Color.red)
                            .opacity(0.6),
                        radius: 4
                    )

                Text(stateObject.isActive ? "ACTIVE" : "INACTIVE")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .tracking(1)
            }

            Rectangle()
                .fill(Color.white.opacity(0.1))
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 6) {
                LabeledValue(label: "ACTION", value: stateObject.lastAction)
                LabeledValue(label: "CODE", value: String(format: "0x%02X", stateObject.lastKeyCode))
                LabeledValue(
                    label: "CURSOR",
                    value: String(format: "%.0f, %.0f", stateObject.cursorPosition.x, stateObject.cursorPosition.y)
                )
            }
        }
        .padding(14)
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(.white.opacity(0.9))
        .background(LiquidGlassBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.4), .clear, .white.opacity(0.1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
        )
        .shadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 10)
        .frame(width: 200)
    }
}

// MARK: - LiquidGlassBackground

struct LiquidGlassBackground: View {
    var body: some View {
        ZStack {
            // Natives macOS Material (Refraktion)
            VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)

            // "Liquid" Gloss Layer
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.12), location: 0),
                    .init(color: .white.opacity(0.04), location: 0.4),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

// MARK: - LabeledValue

struct LabeledValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundColor(.white.opacity(0.4))
                .font(.system(size: 9, weight: .bold))
                .frame(width: 45, alignment: .leading)
            Text(value)
                .fontWeight(.medium)
        }
    }
}

// MARK: - VisualEffectView

/// Hosts an `NSVisualEffectView` for the native material.
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context _: Context) {
        // Only update if changed to avoid layout recursion
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
    }
}
