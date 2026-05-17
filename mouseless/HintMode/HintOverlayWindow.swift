import Cocoa
import Combine
import SwiftUI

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

// MARK: - HintOverlayState

/// Observable state for hint overlay — single manual notification per update cycle
class HintOverlayState: ObservableObject {
    var elements: [HintableElement] = []
    var typedChars = ""
    var isContextMenu = false
    var selectedHint: String?
    var targetHint: String?
    var isDragging = false
    var selectedIsTextElement = false
    var hintLabelScale: CGFloat = 1.0
    var containerFrame: CGRect = .zero

    /// Batch-update all props and fire ONE objectWillChange notification
    func update(
        elements: [HintableElement],
        presentation: HintOverlayPresentation,
        containerFrame: CGRect
    ) {
        self.elements = elements
        typedChars = presentation.typed
        isContextMenu = presentation.isContextMenu
        selectedHint = presentation.selectedHint
        targetHint = presentation.targetHint
        isDragging = presentation.isDragging
        selectedIsTextElement = presentation.selectedIsTextElement
        hintLabelScale = presentation.hintLabelScale
        self.containerFrame = containerFrame
        objectWillChange.send()
    }
}

// MARK: - HintOverlayWindow

class HintOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: ScreenGeometry.desktopFrame(),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        // Setze das Level extrem hoch, damit es über Menüs erscheint
        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        // Alternative falls statusBar nicht reicht: .screenSaver

        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Wichtig: Das Fenster darf nicht "aktiviert" werden, da sonst das Menü schließt
        canHide = false

        // We manage the window lifecycle ourselves
        isReleasedWhenClosed = false
    }

    // MARK: - Internal

    /// Parameter isContextMenu + selectedHint for ActionMode highlighting
    /// targetHint + isDragging for drag-and-drop mode
    /// selectedIsTextElement: when true and selectedHint set, show text highlight instead of badge
    /// hintLabelScale: scale factor for hint labels (default 1.0)
    func showHints(
        _ elements: [HintableElement],
        typed: String = "",
        isContextMenu: Bool = false,
        selectedHint: String? = nil,
        targetHint: String? = nil,
        isDragging: Bool = false,
        selectedIsTextElement: Bool = false,
        hintLabelScale: CGFloat = 1.0
    ) {
        let windowFrame = ScreenGeometry.desktopFrame()
        let accessibilityContainerFrame = ScreenGeometry.accessibilityDesktopFrame()
        guard !windowFrame.isEmpty, !accessibilityContainerFrame.isEmpty else {
            return
        }
        let presentation = HintOverlayPresentation(
            typed: typed,
            isContextMenu: isContextMenu,
            selectedHint: selectedHint,
            targetHint: targetHint,
            isDragging: isDragging,
            selectedIsTextElement: selectedIsTextElement,
            hintLabelScale: hintLabelScale
        )

        // First show: full window setup (expensive AppKit/WindowServer ops)
        if overlayState == nil {
            level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
            alphaValue = 1
            setFrame(windowFrame, display: false)

            let s = HintOverlayState()
            overlayState = s
            contentView = NSHostingView(rootView: HintOverlayView(state: s))
        } else if frame != windowFrame {
            setFrame(windowFrame, display: false)
        }

        // Batch-update state — single objectWillChange notification
        overlayState?.update(
            elements: elements,
            presentation: presentation,
            containerFrame: accessibilityContainerFrame
        )

        if !isShowing {
            isShowing = true
            orderFrontRegardless()
        }
    }

    func dismiss() {
        isShowing = false
        logInfo(.hintMode, "HintOverlayWindow.dismiss() called")

        // Make fully transparent first
        alphaValue = 0

        // Replace SwiftUI content with empty view to break retain cycles
        contentView = NSView()
        overlayState = nil

        // Lower window level
        level = .normal

        // Hide window multiple ways to ensure it works
        setIsVisible(false)
        orderOut(nil)

        // Move off-screen as extra safety
        setFrame(NSRect(x: -10_000, y: -10_000, width: 1, height: 1), display: false)

        // Clear content completely
        contentView = nil

        // Force close the window to release it
        close()

        logInfo(.hintMode, "HintOverlayWindow.dismiss() completed")
    }

    // MARK: - Private

    private var overlayState: HintOverlayState?
    private var isShowing = false
}

extension HintOverlayWindow {
    /// Force refresh the window content (helps with SwiftUI rendering issues)
    func refreshContent() {
        // Avoid layout recursion by deferring the display update
        DispatchQueue.main.async { [weak self] in
            self?.contentView?.needsDisplay = true
        }
    }
}

// MARK: - HintOverlayView

struct HintOverlayView: View {
    @ObservedObject var state: HintOverlayState

    var body: some View {
        let selectedLower = state.selectedHint?.lowercased()
        ZStack(alignment: .topLeading) {
            ForEach(state.elements.filter { $0.hint.hasPrefix(state.typedChars) }) { element in
                let localFrame = ScreenGeometry.localRect(element.frame, in: state.containerFrame)
                let isSelected = element.hint.lowercased() == selectedLower
                let showTextHighlight = isSelected && state.selectedIsTextElement && element.isTextElement

                if state.isContextMenu {
                    // CONTEXT MENU STYLE
                    ContextMenuHintLabel(hint: element.hint, typed: state.typedChars, scale: state.hintLabelScale)
                        .position(
                            x: localFrame.minX + 25,
                            y: localFrame.midY
                        )
                } else if showTextHighlight {
                    // TEXT HIGHLIGHT MODE - Show frame around text instead of badge
                    TextHighlightFrame(frame: localFrame)
                } else {
                    // STANDARD STYLE - Position at top-left with small offset
                    HintLabel(
                        hint: element.hint,
                        typed: state.typedChars,
                        isSelected: isSelected,
                        isTarget: element.hint == state.targetHint,
                        isDragSource: state.isDragging && isSelected,
                        scale: state.hintLabelScale
                    )
                    .position(
                        x: localFrame.minX + 12 * state.hintLabelScale,
                        y: localFrame.minY + 10 * state.hintLabelScale
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - TextHighlightFrame

/// Highlights text element directly in the UI (replaces hint badge when selected)
struct TextHighlightFrame: View {
    let frame: CGRect

    var body: some View {
        // Position the highlight exactly over the element
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.cyan.opacity(0.2))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.cyan, lineWidth: 2)
            )
            .frame(width: frame.width + 8, height: frame.height + 4)
            .position(x: frame.midX, y: frame.midY)
            .shadow(color: .cyan.opacity(0.5), radius: 8)
    }
}

// MARK: - ContextMenuHintLabel

/// Neues natives Design Label
struct ContextMenuHintLabel: View {
    let hint: String
    let typed: String
    var scale: CGFloat = 1.0

    var body: some View {
        HStack(spacing: 0) {
            Text(typed.uppercased())
                .foregroundColor(.blue.opacity(0.6)) // Getipptes leicht transparent

            Text(String(hint.dropFirst(typed.count)).uppercased())
                .foregroundColor(.blue) // Hauptfarbe Blau (Mac System Style)
        }
        .font(.system(size: 13 * scale, weight: .bold, design: .rounded))
        .padding(.horizontal, 6 * scale)
        .padding(.vertical, 2 * scale)
        .background(
            Capsule()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.15), radius: 2, x: 0, y: 1)
        )
        // Kleiner Indicator Pfeil nach rechts?
        .overlay(alignment: .trailing) {
            // Optional: kleiner Punkt oder Pfeil
        }
    }
}

// MARK: - HintLabel

struct HintLabel: View {
    // MARK: - Internal

    let hint: String
    let typed: String
    var isSelected = false
    var isTarget = false
    var isDragSource = false
    var scale: CGFloat = 1.0

    var body: some View {
        HStack(spacing: 0) {
            Text(typed.uppercased())
                .foregroundColor(isHighlighted ? .black.opacity(0.5) : .white.opacity(0.5))

            Text(String(hint.dropFirst(typed.count)).uppercased())
                .foregroundColor(isHighlighted ? .black : .white)
        }
        .font(.system(size: fontSize, weight: .bold, design: .monospaced))
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background(backgroundColor)
        .cornerRadius(cornerRadius)
        .shadow(color: .black.opacity(isHighlighted ? 0.5 : 0.3), radius: isHighlighted ? 8 : 3)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(isHighlighted ? 0.8 : 0), lineWidth: 2)
        )
        .overlay(
            // Drag indicator icon for source
            Group {
                if isDragSource {
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 10 * scale))
                        .foregroundColor(.white)
                        .offset(x: 20 * scale, y: -10 * scale)
                }
            }
        )
        .scaleEffect(isHighlighted ? 1.1 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHighlighted)
    }

    // MARK: - Private

    private var fontSize: CGFloat {
        (isHighlighted ? 14 : 12) * scale
    }

    private var hPadding: CGFloat {
        (isHighlighted ? 8 : 5) * scale
    }

    private var vPadding: CGFloat {
        (isHighlighted ? 5 : 3) * scale
    }

    private var cornerRadius: CGFloat {
        (isHighlighted ? 6 : 4) * scale
    }

    private var backgroundColor: Color {
        if isDragSource {
            Color.orange // Drag source = orange
        } else if isTarget {
            Color.green // Drag target = green
        } else if isSelected {
            Color.cyan // Selected (action mode) = cyan
        } else {
            Color.orange // Default
        }
    }

    private var isHighlighted: Bool {
        isSelected || isTarget || isDragSource
    }
}
