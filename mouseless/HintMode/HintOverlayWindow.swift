import AppKit

// MARK: - HintOverlayPresentation

struct HintOverlayPresentation {
    let typed: String
    let isContextMenu: Bool
    let selectedHint: String?
    let targetHint: String?
    let isDragging: Bool
    let selectedIsTextElement: Bool
    let hintLabelScale: CGFloat
}

// MARK: - HintOverlay

/// Passive presentation only. Target ownership and validation remain in the mode controllers.
/// One `HintOverlayWindow` per display (`DisplayOverlayPool`); each draws the targets on its display in local
/// coordinates. A badge that straddles a display edge is drawn by both windows and clipped by each.
final class HintOverlay {
    // MARK: - Lifecycle

    init(geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current }) {
        self.geometry = geometry
    }

    // MARK: - Internal

    /// Badges sit inside the target's top-left corner; this margin keeps one whose target ends just beyond an edge.
    static let badgeMargin: CGFloat = 32

    var windows: [HintOverlayWindow] {
        pool.windows
    }

    func showHints(
        _ elements: [HintableElement],
        typed: String = "",
        isContextMenu: Bool = false,
        selectedHint: String? = nil,
        targetHint: String? = nil,
        isDragging: Bool = false,
        selectedIsTextElement: Bool = false,
        hintLabelScale: CGFloat = 1.0,
        present: Bool = true
    ) {
        let presentation = HintOverlayPresentation(
            typed: typed,
            isContextMenu: isContextMenu,
            selectedHint: selectedHint,
            targetHint: targetHint,
            isDragging: isDragging,
            selectedIsTextElement: selectedIsTextElement,
            hintLabelScale: hintLabelScale
        )
        let geometry = geometry()
        let frames = elements.map { GlobalRect(global: $0.frame) }
        for (display, window) in pool.reconcile(with: geometry, retire: { $0.dismiss() }) {
            let onDisplay = geometry.localRects(frames, on: display, margin: Self.badgeMargin)
                .map { elements[$0.index] }
            window.show(onDisplay, presentation: presentation, displayFrame: display.frame, present: present)
        }
    }

    func hide() {
        pool.windows.forEach { $0.orderOut(nil) }
    }

    func dismiss() {
        pool.removeAll { $0.dismiss() }
    }

    func refreshContent() {
        pool.windows.forEach { $0.refreshContent() }
    }

    // MARK: - Private

    private let geometry: () -> DisplayGeometry
    private let pool = DisplayOverlayPool { _ in HintOverlayWindow() }
}

// MARK: - HintOverlayWindow

/// Borderless, click-through window covering exactly one display.
final class HintOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        isReleasedWhenClosed = false
        contentView = drawingView
    }

    // MARK: - Internal

    func show(
        _ elements: [HintableElement],
        presentation: HintOverlayPresentation,
        displayFrame: GlobalRect,
        present: Bool
    ) {
        drawingView.update(elements: elements, presentation: presentation, containerFrame: displayFrame.cgRect)
        if elements.isEmpty {
            // Nothing on this display: don't composite a transparent full-screen window.
            orderOut(nil)
        } else if present, !isVisible {
            orderFrontRegardless()
        }
    }

    func dismiss() {
        orderOut(nil)
        drawingView.clear()
        close()
    }

    func refreshContent() {
        drawingView.needsDisplay = true
    }

    // MARK: - Private

    private let drawingView = HintOverlayDrawingView()
}
