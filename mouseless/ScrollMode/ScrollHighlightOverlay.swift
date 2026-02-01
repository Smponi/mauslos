import Cocoa
import Combine
import SwiftUI

// MARK: - ScrollHighlightOverlay

/// Full-screen transparent overlay showing a cyan border around the active scroll target.
/// Same visual style as TextHighlightFrame in HintOverlayWindow.
class ScrollHighlightOverlay: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        isReleasedWhenClosed = false
    }

    // MARK: - Internal

    func showHighlight(frame: CGRect, animated: Bool = true) {
        guard let screen = NSScreen.main else { return }

        if highlightState == nil {
            setFrame(screen.frame, display: false)
            let state = HighlightState()
            highlightState = state
            contentView = NSHostingView(rootView: ScrollHighlightView(state: state))
        }

        highlightState?.update(frame: frame, animated: animated)

        if !isShowing {
            isShowing = true
            orderFrontRegardless()
        }
    }

    func dismiss(animated: Bool = true) {
        guard isShowing else { return }

        if animated {
            // Trigger fade-out via SwiftUI state
            highlightState?.isVisible = false

            // Tear down after animation completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.teardown()
            }
        } else {
            teardown()
        }
    }

    // MARK: - Private

    private var highlightState: HighlightState?
    private var isShowing = false

    private func teardown() {
        isShowing = false
        alphaValue = 0
        contentView = NSView()
        highlightState = nil
        level = .normal
        setIsVisible(false)
        orderOut(nil)
        setFrame(NSRect(x: -10_000, y: -10_000, width: 1, height: 1), display: false)
        contentView = nil
        close()
    }
}

// MARK: - ScrollHintOverlayWindow

/// Overlay for scroll area hints — positions labels centered in each scroll area
/// instead of at the top-left corner (which looks misplaced on large areas).
class ScrollHintOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        isReleasedWhenClosed = false
    }

    // MARK: - Internal

    func showHints(_ elements: [HintableElement], typed: String = "", hintLabelScale: CGFloat = 1.0) {
        guard let screen = NSScreen.main else { return }

        if hintState == nil {
            setFrame(screen.frame, display: false)
            let state = ScrollHintState()
            hintState = state
            contentView = NSHostingView(rootView: ScrollHintView(state: state))
        }

        hintState?.update(elements: elements, typed: typed, scale: hintLabelScale)

        if !isShowing {
            isShowing = true
            alphaValue = 1
            orderFrontRegardless()
        }
    }

    func dismiss() {
        isShowing = false
        alphaValue = 0
        contentView = NSView()
        hintState = nil
        level = .normal
        setIsVisible(false)
        orderOut(nil)
        setFrame(NSRect(x: -10_000, y: -10_000, width: 1, height: 1), display: false)
        contentView = nil
        close()
    }

    // MARK: - Private

    private var hintState: ScrollHintState?
    private var isShowing = false
}

// MARK: - ScrollHintState

private class ScrollHintState: ObservableObject {
    var elements: [HintableElement] = []
    var typedChars = ""
    var hintLabelScale: CGFloat = 1.0

    func update(elements: [HintableElement], typed: String, scale: CGFloat) {
        self.elements = elements
        self.typedChars = typed
        self.hintLabelScale = scale
        objectWillChange.send()
    }
}

// MARK: - ScrollHintView

private struct ScrollHintView: View {
    @ObservedObject var state: ScrollHintState

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(state.elements.filter { $0.hint.hasPrefix(state.typedChars) }) { element in
                // Semi-transparent overlay per scroll area
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.4), lineWidth: 1, antialiased: true)
                    )
                    .frame(width: element.frame.width, height: element.frame.height)
                    .position(x: element.frame.midX, y: element.frame.midY)

                // Centered hint label
                HintLabel(
                    hint: element.hint,
                    typed: state.typedChars,
                    scale: state.hintLabelScale
                )
                .position(x: element.frame.midX, y: element.frame.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - HighlightState

private class HighlightState: ObservableObject {
    var targetFrame: CGRect = .zero
    @Published var isVisible = false
    var animated = true

    func update(frame: CGRect, animated: Bool) {
        self.animated = animated
        targetFrame = frame
        objectWillChange.send()

        // Trigger fade-in after 1 frame delay
        if !isVisible {
            if animated {
                DispatchQueue.main.async {
                    self.isVisible = true
                }
            } else {
                isVisible = true
            }
        }
    }
}

// MARK: - ScrollHighlightView

private struct ScrollHighlightView: View {
    @ObservedObject var state: HighlightState

    var body: some View {
        ZStack(alignment: .topLeading) {
            if state.targetFrame != .zero {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.7), lineWidth: 1.5)
                    )
                    .frame(width: state.targetFrame.width + 4,
                           height: state.targetFrame.height + 4)
                    .position(x: state.targetFrame.midX, y: state.targetFrame.midY)
                    .shadow(color: .cyan.opacity(0.25), radius: 5)
                    .opacity(state.isVisible ? 1 : 0)
                    .scaleEffect(state.isVisible ? 1.0 : 0.96)
                    .animation(state.animated ? .easeOut(duration: 0.25) : nil, value: state.isVisible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
