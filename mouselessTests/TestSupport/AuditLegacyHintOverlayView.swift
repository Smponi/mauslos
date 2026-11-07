import AppKit
import Combine
@testable import mouseless
import SwiftUI

// MARK: - AuditLegacyHintOverlayState

/// Observable state for hint overlay — single manual notification per update cycle
class AuditLegacyHintOverlayState: ObservableObject {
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

// MARK: - AuditLegacyHintOverlayView

struct AuditLegacyHintOverlayView: View {
    @ObservedObject var state: AuditLegacyHintOverlayState

    var body: some View {
        let selectedLower = state.selectedHint?.lowercased()
        ZStack(alignment: .topLeading) {
            ForEach(state.elements.filter { $0.hint.hasPrefix(state.typedChars) }) { element in
                let localFrame = GlobalRect(global: state.containerFrame)
                    .localRect(of: GlobalRect(global: element.frame))
                let isSelected = element.hint.lowercased() == selectedLower
                let showTextHighlight = isSelected && state.selectedIsTextElement && element.isTextElement

                if state.isContextMenu {
                    // CONTEXT MENU STYLE
                    AuditContextMenuHintLabel(hint: element.hint, typed: state.typedChars, scale: state.hintLabelScale)
                        .position(
                            x: localFrame.minX + 25,
                            y: localFrame.midY
                        )
                } else if showTextHighlight {
                    // TEXT HIGHLIGHT MODE - Show frame around text instead of badge
                    AuditTextHighlightFrame(frame: localFrame)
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

// MARK: - AuditTextHighlightFrame

/// Highlights text element directly in the UI (replaces hint badge when selected)
struct AuditTextHighlightFrame: View {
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

// MARK: - AuditContextMenuHintLabel

/// Neues natives Design Label
struct AuditContextMenuHintLabel: View {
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
