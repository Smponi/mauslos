import CoreGraphics
import ApplicationServices

struct HintableElement: Identifiable {
    let id = UUID()
    let element: AXUIElement
    let frame: CGRect
    var hint: String
    let description: String?
    
    var centerPoint: CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }
}
