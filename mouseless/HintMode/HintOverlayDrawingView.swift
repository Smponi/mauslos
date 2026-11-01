import AppKit

/// One backing surface, prepared glyphs and damage tracking instead of one SwiftUI subtree per target.
/// Selection changes are immediate; no implicit layout animations compete with keyboard repeat.
final class HintOverlayDrawingView: NSView {
    // MARK: - Lifecycle

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    // MARK: - Internal

    override var isFlipped: Bool {
        true
    }

    override var isOpaque: Bool {
        false
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        badges.removeAll(keepingCapacity: true)
        if let input {
            update(elements: input.elements, presentation: input.presentation, containerFrame: input.containerFrame)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        context.clear(dirtyRect)
        for item in items where needsToDraw(item.damageBounds) {
            if let highlight = item.highlight {
                drawHighlight(highlight, in: context)
            } else {
                item.badge?.draw(center: item.center, in: context)
            }
        }
    }

    /// `containerFrame` is the global frame this view covers (its display); element frames are global too.
    func update(elements: [HintableElement], presentation: HintOverlayPresentation, containerFrame: CGRect) {
        input = Input(elements: elements, presentation: presentation, containerFrame: containerFrame)
        let scale = presentation.hintLabelScale.isFinite && presentation.hintLabelScale > 0
            ? presentation.hintLabelScale : 1
        let selected = presentation.selectedHint?.lowercased()
        var next: [Item] = []
        effectiveAppearance.performAsCurrentDrawingAppearance {
            next = elements.compactMap { element in
                guard element.hint.hasPrefix(presentation.typed) else {
                    return nil
                }
                let frame = GlobalRect(global: containerFrame).localRect(of: GlobalRect(global: element.frame))
                guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite,
                      frame.width > 0, frame.height > 0
                else {
                    return nil
                }
                let isSelected = element.hint.lowercased() == selected
                if !presentation.isContextMenu, isSelected, presentation.selectedIsTextElement, element.isTextElement {
                    let highlight = frame.insetBy(dx: -4, dy: -2)
                    return Item(
                        id: element.id,
                        center: .zero,
                        highlight: highlight,
                        badge: nil,
                        damageBounds: highlight.insetBy(dx: -18, dy: -18).integral
                    )
                }
                let style = style(for: element, presentation: presentation, isSelected: isSelected)
                let drawing = badge(for: HintBadgeKey(
                    hint: element.hint,
                    typed: presentation.typed,
                    style: style,
                    scale: scale
                ))
                let center = presentation.isContextMenu
                    ? CGPoint(x: frame.minX + 25, y: frame.midY)
                    : CGPoint(x: frame.minX + 12 * scale, y: frame.minY + 10 * scale)
                return Item(
                    id: element.id,
                    center: center,
                    highlight: nil,
                    badge: drawing,
                    damageBounds: drawing.damageBounds(center: center)
                )
            }
        }
        invalidateChanges(from: items, to: next)
        items = next
    }

    func clear() {
        items.forEach { setNeedsDisplay($0.damageBounds) }
        items = []
        input = nil
        badges.removeAll(keepingCapacity: false)
    }

    // MARK: - Private

    private struct Input {
        let elements: [HintableElement]
        let presentation: HintOverlayPresentation
        let containerFrame: CGRect
    }

    private struct Item: Equatable {
        let id: UUID
        let center: CGPoint
        let highlight: CGRect?
        let badge: HintBadgeDrawing?
        let damageBounds: CGRect

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id && lhs.center == rhs.center && lhs.highlight == rhs.highlight &&
                lhs.badge?.key == rhs.badge?.key && lhs.damageBounds == rhs.damageBounds
        }
    }

    private var input: Input?
    private var items: [Item] = []
    private var badges: [HintBadgeKey: HintBadgeDrawing] = [:]
    private let badgeCacheLimit = 1024

    private func badge(for key: HintBadgeKey) -> HintBadgeDrawing {
        if let drawing = badges[key] {
            return drawing
        }
        let drawing = HintBadgeDrawing(key: key)
        if badges.count < badgeCacheLimit {
            badges[key] = drawing
        }
        return drawing
    }

    private func style(
        for element: HintableElement,
        presentation: HintOverlayPresentation,
        isSelected: Bool
    )
        -> HintBadgeStyle {
        if presentation.isContextMenu {
            return .contextMenu
        }
        if presentation.isDragging, isSelected {
            return .dragSource
        }
        if element.hint == presentation.targetHint {
            return .target
        }
        return isSelected ? .selected : .standard
    }

    private func invalidateChanges(from previous: [Item], to next: [Item]) {
        // Ordering is paint order, including when a reorder accompanies another content change.
        guard previous.map(\.id) == next.map(\.id) else {
            previous.forEach { setNeedsDisplay($0.damageBounds) }
            next.forEach { setNeedsDisplay($0.damageBounds) }
            return
        }
        for (old, new) in zip(previous, next) where old != new {
            setNeedsDisplay(old.damageBounds)
            setNeedsDisplay(new.damageBounds)
        }
    }

    private func drawHighlight(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        context.setShadow(offset: .zero, blur: 8, color: NSColor.cyan.withAlphaComponent(0.5).cgColor)
        context.addPath(path)
        context.setFillColor(NSColor.cyan.withAlphaComponent(0.2).cgColor)
        context.setStrokeColor(NSColor.cyan.cgColor)
        context.setLineWidth(2)
        context.drawPath(using: .fillStroke)
        context.restoreGState()
    }
}
