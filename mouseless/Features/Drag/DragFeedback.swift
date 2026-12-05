import Cocoa
import SwiftUI

// MARK: - DragStage

/// What the user is doing in a keyboard drag, for on-screen guidance.
enum DragStage: Equatable {
    /// Hint/Grid (Drag) opened: choose the item to move.
    case pickSource(DragPicker)
    /// Source chosen (marked on screen): choose where it goes.
    case pickTarget(DragPicker, source: GlobalPoint)
    /// The gesture is playing from `source`; no text, the moving pointer is the feedback.
    case dropping(source: GlobalPoint)
    /// Toggle Drag holds the button at `origin`; motion keys carry the item.
    case holding(origin: GlobalPoint)
}

// MARK: - DragPicker

enum DragPicker: Equatable {
    case hint
    case grid
}

// MARK: - DragFeedbackPresenting

@MainActor
protocol DragFeedbackPresenting: AnyObject {
    func present(_ stage: DragStage)
    func dismiss()
}

// MARK: - DragFeedbackPresenter

/// HUD line per step plus a pulsing ring on the picked source, so the user always knows what the next key does
/// and where the item will come from.
final class DragFeedbackPresenter: DragFeedbackPresenting {
    // MARK: - Lifecycle

    init(hud: FeedbackHUD? = nil, geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current }) {
        self.hud = hud ?? .shared
        self.geometry = geometry
    }

    // MARK: - Internal

    func present(_ stage: DragStage) {
        switch stage {
        case let .pickSource(picker):
            marker.hide()
            hud.present(DragFeedbackCopy.pickSource(picker), duration: Self.guidanceDuration)
        case let .pickTarget(picker, source):
            marker.show(at: source, geometry: geometry())
            hud.present(DragFeedbackCopy.pickTarget(picker), duration: Self.guidanceDuration)
        case let .dropping(source):
            hud.dismiss()
            marker.show(at: source, geometry: geometry())
        case let .holding(origin):
            marker.show(at: origin, geometry: geometry())
            hud.present(DragFeedbackCopy.holding, duration: Self.guidanceDuration)
        }
    }

    func dismiss() {
        hud.dismiss()
        marker.hide()
    }

    // MARK: - Private

    /// Guidance stays while the step lasts; every exit path calls `dismiss()`.
    private static let guidanceDuration: Duration = .seconds(120)

    private let hud: FeedbackHUD
    private let geometry: () -> DisplayGeometry
    private let marker = DragSourceMarker()
}

// MARK: - DragFeedbackCopy

enum DragFeedbackCopy {
    static let holding = UserFeedback(
        symbolName: "hand.draw",
        title: String(localized: "Holding the mouse button"),
        detail: String(localized: "Move with your keys, press Toggle Drag again to drop")
    )

    static func pickSource(_ picker: DragPicker) -> UserFeedback {
        UserFeedback(
            symbolName: "hand.point.up.left",
            title: String(localized: "Drag: pick what to move"),
            detail: picker == .hint
                ? String(localized: "Type its label · Esc cancels")
                : String(localized: "Pick its spot on the grid · Esc cancels")
        )
    }

    static func pickTarget(_ picker: DragPicker) -> UserFeedback {
        UserFeedback(
            symbolName: "arrow.down.to.line",
            title: String(localized: "Now pick where to drop it"),
            detail: picker == .hint
                ? String(localized: "⌫ picks another item · Esc cancels")
                : String(localized: "Esc cancels — nothing is moved")
        )
    }
}

// MARK: - DragSourceMarker

/// Small click-through ring over the picked source. One tiny window on the display that holds the point — not a
/// desktop-wide overlay.
final class DragSourceMarker {
    // MARK: - Internal

    func show(at point: GlobalPoint, geometry: DisplayGeometry) {
        let window = window ?? makeWindow()
        self.window = window
        let center = geometry.appKitPoint(point)
        let side = Self.side
        window.setFrame(
            NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side),
            display: false
        )
        guard !window.isVisible else {
            return
        }
        window.contentView = NSHostingView(rootView: DragSourceMarkerView())
        window.alphaValue = 1
        window.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
        window?.contentView = nil
    }

    // MARK: - Private

    private static let side: CGFloat = 64

    private var window: NSWindow?

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        // Above Hint/Grid overlays (status window level) so the ring stays visible while the target is picked.
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)) + 1)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.setAccessibilityElement(false)
        return window
    }
}

// MARK: - DragSourceMarkerView

private struct DragSourceMarkerView: View {
    // MARK: - Internal

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.accentColor.opacity(0.35), lineWidth: 2)
                .scaleEffect(pulsing ? 1 : 0.55)
                .opacity(pulsing ? 0 : 1)
            Circle()
                .stroke(Color.accentColor, lineWidth: 3)
                .frame(width: 26, height: 26)
                .shadow(color: Color.accentColor.opacity(0.6), radius: 6)
            Circle()
                .fill(Color.accentColor)
                .frame(width: 8, height: 8)
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else {
                return
            }
            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }

    // MARK: - Private

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false
}
