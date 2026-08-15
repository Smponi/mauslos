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
            contentRect: ScreenGeometry.desktopFrame(),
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
        let windowFrame = ScreenGeometry.desktopFrame()
        let accessibilityContainerFrame = ScreenGeometry.accessibilityDesktopFrame()
        guard !windowFrame.isEmpty, !accessibilityContainerFrame.isEmpty else {
            return
        }

        if highlightState == nil {
            setFrame(windowFrame, display: false)
            let state = HighlightState()
            highlightState = state
            contentView = NSHostingView(rootView: ScrollHighlightView(state: state))
        } else if self.frame != windowFrame {
            setFrame(windowFrame, display: false)
        }

        highlightState?.update(frame: frame, animated: animated, containerFrame: accessibilityContainerFrame)

        if !isShowing {
            isShowing = true
            orderFrontRegardless()
        }
    }

    func dismiss(animated: Bool = true) {
        guard isShowing else {
            return
        }

        teardownTask?.cancel()
        teardownTask = nil

        if animated {
            // Trigger fade-out via SwiftUI state
            highlightState?.isVisible = false

            // Tear down after animation completes
            teardownTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else {
                    return
                }
                self?.teardown()
            }
        } else {
            teardown()
        }
    }

    // MARK: - Private

    private var highlightState: HighlightState?
    private var isShowing = false
    private var teardownTask: Task<Void, Never>?

    private func teardown() {
        teardownTask?.cancel()
        teardownTask = nil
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
            contentRect: ScreenGeometry.desktopFrame(),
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
        let windowFrame = ScreenGeometry.desktopFrame()
        let accessibilityContainerFrame = ScreenGeometry.accessibilityDesktopFrame()
        guard !windowFrame.isEmpty, !accessibilityContainerFrame.isEmpty else {
            return
        }

        if hintState == nil {
            setFrame(windowFrame, display: false)
            let state = ScrollHintState()
            hintState = state
            contentView = NSHostingView(rootView: ScrollHintView(state: state))
        } else if frame != windowFrame {
            setFrame(windowFrame, display: false)
        }

        hintState?.update(
            elements: elements,
            typed: typed,
            scale: hintLabelScale,
            containerFrame: accessibilityContainerFrame
        )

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
    var containerFrame: CGRect = .zero

    func update(elements: [HintableElement], typed: String, scale: CGFloat, containerFrame: CGRect) {
        self.elements = elements
        typedChars = typed
        hintLabelScale = scale
        self.containerFrame = containerFrame
        objectWillChange.send()
    }
}

// MARK: - ScrollHintView

private struct ScrollHintView: View {
    @ObservedObject var state: ScrollHintState

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(state.elements.filter { $0.hint.hasPrefix(state.typedChars) }) { element in
                let localFrame = ScreenGeometry.localRect(element.frame, in: state.containerFrame)
                // Semi-transparent overlay per scroll area
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.4), lineWidth: 1, antialiased: true)
                    )
                    .frame(width: localFrame.width, height: localFrame.height)
                    .position(x: localFrame.midX, y: localFrame.midY)

                // Centered hint label
                HintLabel(
                    hint: element.hint,
                    typed: state.typedChars,
                    scale: state.hintLabelScale
                )
                .position(x: localFrame.midX, y: localFrame.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - HighlightState

private class HighlightState: ObservableObject {
    var targetFrame: CGRect = .zero
    var containerFrame: CGRect = .zero
    @Published var isVisible = false
    var animated = true

    func update(frame: CGRect, animated: Bool, containerFrame: CGRect) {
        self.animated = animated
        targetFrame = frame
        self.containerFrame = containerFrame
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
                let localFrame = ScreenGeometry.localRect(state.targetFrame, in: state.containerFrame)
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.cyan.opacity(0.7), lineWidth: 1.5)
                    )
                    .frame(width: localFrame.width + 4, height: localFrame.height + 4)
                    .position(x: localFrame.midX, y: localFrame.midY)
                    .shadow(color: .cyan.opacity(0.25), radius: 5)
                    .opacity(state.isVisible ? 1 : 0)
                    .scaleEffect(state.isVisible ? 1.0 : 0.96)
                    .animation(state.animated ? .easeOut(duration: 0.25) : nil, value: state.isVisible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
