import Cocoa
import SwiftUI

class StatusOverlay {
    private var window: NSWindow?
    private var currentState = OverlayState()
    
    struct OverlayState {
        var isActive = false
        var lastAction = "None"
        var lastKeyCode: UInt16 = 0
        var cursorPosition = CGPoint.zero
    }
    
    func setActive(_ active: Bool) {
        currentState.isActive = active
        currentState.cursorPosition = MouseController.shared.currentPosition
        updateWindow()
        
        if active {
            showWindow()
        }
    }
    
    func logAction(_ action: String, keyCode: UInt16) {
        currentState.lastAction = action
        currentState.lastKeyCode = keyCode
        currentState.cursorPosition = MouseController.shared.currentPosition
        updateWindow()
    }
    
    private func showWindow() {
        if window == nil {
            createWindow()
        }
        window?.orderFrontRegardless()
    }
    
    func hide() {
        window?.orderOut(nil)
    }
    
    private func updateWindow() {
        guard let window = window else { return }
        window.contentView = NSHostingView(rootView: DebugOverlayView(state: currentState))
    }
    
    private func createWindow() {
        let size = CGSize(width: 250, height: 100)
        guard let screen = NSScreen.main else { return }
        
        let origin = CGPoint(
            x: screen.frame.width - size.width - 20,
            y: screen.frame.height - size.height - 60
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
        
        window.contentView = NSHostingView(rootView: DebugOverlayView(state: currentState))
        
        self.window = window
    }
}

struct DebugOverlayView: View {
    let state: StatusOverlay.OverlayState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header mit pulsierendem Status
            HStack(spacing: 8) {
                Circle()
                    .fill(state.isActive ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                    .shadow(
                        color: (state.isActive ? Color.green : Color.red)
                            .opacity(0.6),
                        radius: 4
                    )
                
                Text(state.isActive ? "ACTIVE" : "INACTIVE")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .tracking(1)
            }
            
            Rectangle()
                .fill(Color.white.opacity(0.1))
                .frame(height: 1)
            
            VStack(alignment: .leading, spacing: 6) {
                LabeledValue(label: "ACTION", value: state.lastAction)
                LabeledValue(label: "CODE", value: String(format: "0x%02X", state.lastKeyCode))
                LabeledValue(label: "CURSOR", value: String(format: "%.0f, %.0f", state.cursorPosition.x, state.cursorPosition.y))
            }
        }
        .padding(14)
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(.white.opacity(0.9))
        .background(LiquidGlassBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        // Äußerer Glow für die Objekttrennung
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
                    .init(color: .clear, location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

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

// Helper für das native Material
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
