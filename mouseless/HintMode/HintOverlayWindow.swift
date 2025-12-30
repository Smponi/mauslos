import Cocoa
import SwiftUI

class HintOverlayWindow: NSWindow {
    
    init() {
        // WICHTIG: Das Window muss exakt dem Screen Frame entsprechen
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
        
        // Sicherstellen, dass Frame aktuell ist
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
        // Koordinatenraum: (0,0) ist Top-Left des Screens (bei macOS Standard Screens)
        // SwiftUI im Fullscreen Window übernimmt das 1:1, wenn wir uns nicht im "Flipped" Space verheddern.
        
        ZStack(alignment: .topLeading) { // WICHTIG: Alignment TopLeading
            ForEach(elements.filter { $0.hint.hasPrefix(typedChars) }) { element in
                
                // Debug Box (um zu sehen wo das Element erkannt wird)
                Rectangle()
                    .stroke(Color.red.opacity(0.3), lineWidth: 1)
                    .frame(width: element.frame.width, height: element.frame.height)
                    .position(
                        x: element.frame.midX, // Position setzt die MITTE des Views
                        y: element.frame.midY  // KEIN geometry.size.height Minus hier!
                    )
                
                // Label
                HintLabel(hint: element.hint, typed: typedChars)
                    .position(
                        x: element.frame.midX,
                        y: element.frame.midY
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // .background(Color.blue.opacity(0.1)) // Debug Background
    }
}

struct HintLabel: View {
    let hint: String
    let typed: String
    
    var body: some View {
        HStack(spacing: 0) {
            Text(typed.uppercased())
                .foregroundColor(.white.opacity(0.5))
            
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
