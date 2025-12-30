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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(state.isActive ? Color.green : Color.red)
                    .frame(width: 10, height: 10)
                
                Text(state.isActive ? "ACTIVE" : "INACTIVE")
                    .fontWeight(.bold)
            }
            
            Divider()
            
            LabeledValue(label: "Action", value: state.lastAction)
            LabeledValue(label: "KeyCode", value: "0x\(String(state.lastKeyCode, radix: 16, uppercase: true))")
            LabeledValue(label: "Cursor", value: "\(Int(state.cursorPosition.x)), \(Int(state.cursorPosition.y))")
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(.white)
        .padding(12)
        .background(Color.black.opacity(0.85))
        .cornerRadius(8)
    }
}

struct LabeledValue: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label + ":")
                .foregroundColor(.gray)
            Text(value)
        }
    }
}
