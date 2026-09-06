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

// MARK: - HintOverlayWindow

/// Passive presentation only. Target ownership and validation remain in the mode controllers.
final class HintOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: ScreenGeometry.desktopFrame(),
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
        let windowFrame = ScreenGeometry.desktopFrame()
        let containerFrame = ScreenGeometry.accessibilityDesktopFrame()
        guard !windowFrame.isEmpty, !containerFrame.isEmpty else {
            return
        }
        if frame != windowFrame {
            setFrame(windowFrame, display: false)
        }
        drawingView.update(
            elements: elements,
            presentation: HintOverlayPresentation(
                typed: typed,
                isContextMenu: isContextMenu,
                selectedHint: selectedHint,
                targetHint: targetHint,
                isDragging: isDragging,
                selectedIsTextElement: selectedIsTextElement,
                hintLabelScale: hintLabelScale
            ),
            containerFrame: containerFrame
        )
        if present, !isVisible {
            orderFrontRegardless()
        }
    }

    func hide() {
        orderOut(nil)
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
