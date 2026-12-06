import AppKit
import CoreText

// MARK: - HintBadgeStyle

enum HintBadgeStyle: Hashable {
    case standard
    case selected
    case target
    case dragSource
    case contextMenu

    // MARK: - Internal

    var isHighlighted: Bool {
        self == .selected || self == .target || self == .dragSource
    }

    var background: NSColor {
        switch self {
        case .standard,
             .dragSource: .systemOrange
        case .selected: .cyan
        case .target: .systemGreen
        case .contextMenu: .white
        }
    }
}

// MARK: - HintBadgeKey

/// Cache key for pixels only: it contains no AX identity, target frame or executable capability.
struct HintBadgeKey: Hashable {
    let hint: String
    let typed: String
    let style: HintBadgeStyle
    let scale: CGFloat
}

// MARK: - HintBadgeDrawing

/// Prepared glyphs and geometry. CoreText layout runs once per cached badge variant, never in draw(_:).
final class HintBadgeDrawing {
    // MARK: - Lifecycle

    init(key: HintBadgeKey) {
        self.key = key
        let isContext = key.style == .contextMenu
        let scale = key.scale * (key.style.isHighlighted ? 1.1 : 1)
        let fontSize: CGFloat = isContext ? 13 : (key.style.isHighlighted ? 14 : 12)
        let font = Self.font(size: fontSize * scale, rounded: isContext)
        let foreground: NSColor = isContext ? .systemBlue : (key.style.isHighlighted ? .black : .white)
        let text = NSMutableAttributedString(
            string: key.typed.uppercased(),
            attributes: [.font: font, .foregroundColor: foreground.withAlphaComponent(isContext ? 0.6 : 0.5)]
        )
        text.append(NSAttributedString(
            string: String(key.hint.dropFirst(key.typed.count)).uppercased(),
            attributes: [.font: font, .foregroundColor: foreground]
        ))
        line = CTLineCreateWithAttributedString(text)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        let horizontalPadding: CGFloat = isContext ? 6 : (key.style.isHighlighted ? 8 : 5)
        let verticalPadding: CGFloat = isContext ? 2 : (key.style.isHighlighted ? 5 : 3)
        size = CGSize(
            width: ceil(width) + 2 * horizontalPadding * scale,
            height: ceil(ascent + descent + leading) + 2 * verticalPadding * scale
        )
        baseline = CGPoint(x: horizontalPadding * scale, y: verticalPadding * scale + ascent)
        let radius = isContext ? size.height / 2 : (key.style.isHighlighted ? 6 : 4) * scale
        path = CGPath(
            roundedRect: CGRect(origin: .zero, size: size),
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        fill = key.style.background.cgColor
        shadowRadius = isContext ? 2 : (key.style.isHighlighted ? 8 : 3)
        shadowColor = NSColor.black.withAlphaComponent(isContext ? 0.15 : (key.style.isHighlighted ? 0.5 : 0.3)).cgColor
        dragIcon = key.style == .dragSource
            ? NSImage(systemSymbolName: "hand.draw.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10 * key.scale, weight: .regular))?
            .withSymbolConfiguration(.init(paletteColors: [.white]))
            : nil
    }

    // MARK: - Internal

    let key: HintBadgeKey
    let size: CGSize

    /// Includes antialiasing, stroke, shadow and the optional drag marker.
    func damageBounds(center: CGPoint) -> CGRect {
        var bounds = rect(center: center).insetBy(dx: -shadowRadius * 2 - 2, dy: -shadowRadius * 2 - 2)
        if let dragIcon {
            bounds = bounds.union(iconRect(center: center, size: dragIcon.size))
        }
        return bounds.integral
    }

    func draw(center: CGPoint, in context: CGContext) {
        context.saveGState()
        let rect = rect(center: center)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.setShadow(offset: .zero, blur: shadowRadius, color: shadowColor)
        context.addPath(path)
        context.setFillColor(fill)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        if key.style.isHighlighted {
            context.addPath(path)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
            context.setLineWidth(2)
            context.strokePath()
        }
        context.translateBy(x: baseline.x, y: baseline.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
        if let dragIcon {
            dragIcon.draw(
                in: iconRect(center: center, size: dragIcon.size),
                from: .zero,
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: nil
            )
        }
    }

    // MARK: - Private

    private let line: CTLine
    private let baseline: CGPoint
    private let path: CGPath
    private let fill: CGColor
    private let shadowRadius: CGFloat
    private let shadowColor: CGColor
    private let dragIcon: NSImage?

    private static func font(size: CGFloat, rounded: Bool) -> NSFont {
        guard rounded else {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        }
        let font = NSFont.systemFont(ofSize: size, weight: .bold)
        guard let descriptor = font.fontDescriptor.withDesign(.rounded) else {
            return font
        }
        return NSFont(descriptor: descriptor, size: size) ?? font
    }

    private func rect(center: CGPoint) -> CGRect {
        CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    private func iconRect(center: CGPoint, size: CGSize) -> CGRect {
        CGRect(
            x: center.x + 20 * key.scale - size.width / 2,
            y: center.y - 10 * key.scale - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}
