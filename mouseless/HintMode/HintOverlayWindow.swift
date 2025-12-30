import Cocoa
import SwiftUI

class HintOverlayWindow: NSWindow {
    
    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
    
    func showHints(_ elements: [HintableElement], typed: String = "") {
        guard let screen = NSScreen.main else { return }
        
        setFrame(screen.frame, display: true)
        contentView = NSHostingView(
            rootView: HintOverlayView(elements: elements, typedChars: typed)
        )
        orderFrontRegardless()
    }
    
    func dismiss() {
        orderOut(nil)
    }
}

struct HintOverlayView: View {
    let elements: [HintableElement]
    let typedChars: String
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(elements.filter { $0.hint.hasPrefix(typedChars) }) { element in
                    HintLabel(hint: element.hint, typed: typedChars)
                        .position(
                            x: element.frame.midX,
                            y: geometry.size.height - element.frame.midY
                        )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HintLabel: View {
    let hint: String
    let typed: String
    
    var body: some View {
        HStack(spacing: 0) {
            // Already typed (dimmed)
            Text(typed.uppercased())
                .foregroundColor(.white.opacity(0.5))
            
            // Remaining (bright)
            Text(String(hint.dropFirst(typed.count)).uppercased())
                .foregroundColor(.white)
        }
        .font(.system(size: 12, weight: .bold, design: .monospaced))
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Color.orange)
        .cornerRadius(4)
        .shadow(color: .black.opacity(0.3), radius: 3)
    }
}
