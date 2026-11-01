import Cocoa
import Combine
import SwiftUI

// MARK: - ScrollHighlightOverlay

/// Cyan border around the active scroll target, drawn by one window per display the target touches.
final class ScrollHighlightOverlay {
    // MARK: - Lifecycle

    init(geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current }) {
        self.geometry = geometry
    }

    // MARK: - Internal

    /// `frame` is the validated AX frame (global).
    func showHighlight(frame: CGRect, animated: Bool = true) {
        let geometry = geometry()
        let target = GlobalRect(global: frame)
        for (display, window) in pool.reconcile(with: geometry, retire: { $0.dismiss(animated: false) }) {
            if geometry.localRects([target], on: display, margin: 4).isEmpty {
                window.dismiss(animated: false)
            } else {
                window.showHighlight(frame: frame, displayFrame: display.frame, animated: animated)
            }
        }
    }

    func dismiss(animated: Bool = true) {
        pool.removeAll { $0.dismiss(animated: animated) }
    }

    // MARK: - Private

    private let geometry: () -> DisplayGeometry
    private let pool = DisplayOverlayPool { _ in ScrollHighlightWindow() }
}

// MARK: - ScrollHighlightWindow

/// Transparent overlay over one display showing the scroll target's border.
/// Same visual style as TextHighlightFrame in HintOverlayWindow.
final class ScrollHighlightWindow: NSWindow {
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
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        isReleasedWhenClosed = false
    }

    // MARK: - Internal

    func showHighlight(frame: CGRect, displayFrame: GlobalRect, animated: Bool) {
        if highlightState == nil {
            let state = HighlightState()
            highlightState = state
            contentView = NSHostingView(rootView: ScrollHighlightView(state: state))
        }

        highlightState?.update(frame: frame, animated: animated, containerFrame: displayFrame.cgRect)

        if !isShowing {
            isShowing = true
            alphaValue = 1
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
        setIsVisible(false)
        orderOut(nil)
        contentView = nil
        close()
    }
}

// MARK: - ScrollHintOverlay

/// Scroll area hints on every display; labels are centered in each area instead of at its top-left corner (which
/// looks misplaced on large areas).
final class ScrollHintOverlay {
    // MARK: - Lifecycle

    init(geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current }) {
        self.geometry = geometry
    }

    // MARK: - Internal

    func showHints(_ elements: [HintableElement], typed: String = "", hintLabelScale: CGFloat = 1.0) {
        let geometry = geometry()
        let frames = elements.map { GlobalRect(global: $0.frame) }
        for (display, window) in pool.reconcile(with: geometry, retire: { $0.dismiss() }) {
            let onDisplay = geometry.localRects(frames, on: display).map { elements[$0.index] }
            window.showHints(onDisplay, typed: typed, hintLabelScale: hintLabelScale, displayFrame: display.frame)
        }
    }

    func dismiss() {
        pool.removeAll { $0.dismiss() }
    }

    // MARK: - Private

    private let geometry: () -> DisplayGeometry
    private let pool = DisplayOverlayPool { _ in ScrollHintOverlayWindow() }
}

// MARK: - ScrollHintOverlayWindow

/// Scroll area hints on one display.
final class ScrollHintOverlayWindow: NSWindow {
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
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        isReleasedWhenClosed = false
    }

    // MARK: - Internal

    func showHints(
        _ elements: [HintableElement],
        typed: String,
        hintLabelScale: CGFloat,
        displayFrame: GlobalRect
    ) {
        guard !elements.isEmpty else {
            orderOut(nil)
            return
        }
        if hintState == nil {
            let state = ScrollHintState()
            hintState = state
            contentView = NSHostingView(rootView: ScrollHintView(state: state))
        }

        hintState?.update(
            elements: elements,
            typed: typed,
            scale: hintLabelScale,
            containerFrame: displayFrame.cgRect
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
        setIsVisible(false)
        orderOut(nil)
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
                let localFrame = GlobalRect(global: state.containerFrame)
                    .localRect(of: GlobalRect(global: element.frame))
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
                let localFrame = GlobalRect(global: state.containerFrame)
                    .localRect(of: GlobalRect(global: state.targetFrame))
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
