//
//  GridKeycapDrawing.swift
//  mouseless
//
//  Prepared keycaps and labels for the Grid overlay. CoreText layout runs once per (text, style); draw(_:) only
//  fills a path and draws a line — the same contract as `HintBadgeDrawing`.
//

import AppKit
import CoreText

// MARK: - GridPalette

/// The Grid overlay's few colours. One accent (the Hint orange) means "chosen"; everything else is graphite and
/// paired hairlines (light + dark) so lines read on any content.
enum GridPalette {
    static let accent = NSColor.systemOrange
    static let keycapFill = NSColor(white: 0.1, alpha: 0.86)
    static let keycapGhostFill = NSColor(white: 0.1, alpha: 0.5)
    static let keycapEdge = NSColor.black.withAlphaComponent(0.5)
    static let keycapHighlight = NSColor.white.withAlphaComponent(0.22)
    static let keycapShadow = NSColor.black.withAlphaComponent(0.3)
    static let lightLine = NSColor.white.withAlphaComponent(0.22)
    static let darkLine = NSColor.black.withAlphaComponent(0.16)
    static let bandLine = NSColor.white.withAlphaComponent(0.34)
    static let rowLine = NSColor.white.withAlphaComponent(0.12)
    static let dot = NSColor.white.withAlphaComponent(0.55)
    static let dotEdge = NSColor.black.withAlphaComponent(0.5)
    static let anchor = NSColor.white.withAlphaComponent(0.72)

    static func scrim(_ alpha: CGFloat) -> NSColor {
        NSColor.black.withAlphaComponent(alpha)
    }
}

// MARK: - GridKeycapStyle

enum GridKeycapStyle: Hashable {
    /// Column key in the middle band (step 1).
    case large
    /// Column key repeated in the top and bottom bands (step 1).
    case ghost
    /// Row key inside the chosen column (step 2).
    case small
    /// Bare letter at a cell edge (step 3): which key row a third of the cell belongs to.
    case anchor

    // MARK: - Internal

    var fontSize: CGFloat {
        switch self {
        case .large: 19
        case .ghost: 13
        case .small: 12.5
        case .anchor: 10
        }
    }

    var minimumSize: CGSize {
        switch self {
        case .large: CGSize(width: 40, height: 40)
        case .ghost: CGSize(width: 26, height: 26)
        case .small: CGSize(width: 24, height: 22)
        case .anchor: .zero
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .large: 10
        case .ghost: 7
        case .small: 6
        case .anchor: 0
        }
    }
}

// MARK: - GridKeycapDrawing

final class GridKeycapDrawing {
    // MARK: - Lifecycle

    init(text: String, style: GridKeycapStyle) {
        self.style = style
        let font = NSFont.monospacedSystemFont(ofSize: style.fontSize, weight: .semibold)
        let color: NSColor =
            switch style {
            case .ghost: NSColor.white.withAlphaComponent(0.85)
            case .anchor: GridPalette.anchor
            case .large,
                 .small: .white
            }
        line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color]
        ))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = ceil(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let textHeight = ceil(ascent + descent)
        let minimum = style.minimumSize
        size = CGSize(
            width: max(minimum.width, width + (style == .anchor ? 0 : 16)),
            height: max(minimum.height, textHeight)
        )
        textOrigin = CGPoint(x: (size.width - width) / 2, y: (size.height - textHeight) / 2 + ascent)
        path = style == .anchor ? nil : CGPath(
            roundedRect: CGRect(origin: .zero, size: size),
            cornerWidth: style.cornerRadius,
            cornerHeight: style.cornerRadius,
            transform: nil
        )
    }

    // MARK: - Internal

    let size: CGSize

    /// `context` is a flipped (top-left) context, as `GridOverlayDrawingView` provides.
    func draw(center: CGPoint, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: (center.x - size.width / 2).rounded(), y: (center.y - size.height / 2).rounded())
        if let path {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: GridPalette.keycapShadow.cgColor)
            context.addPath(path)
            let fill = style == .ghost ? GridPalette.keycapGhostFill : GridPalette.keycapFill
            context.setFillColor(fill.cgColor)
            context.fillPath()
            context.restoreGState()
            context.addPath(path)
            context.setStrokeColor(GridPalette.keycapEdge.cgColor)
            context.setLineWidth(0.5)
            context.strokePath()
            context.move(to: CGPoint(x: style.cornerRadius, y: 0.75))
            context.addLine(to: CGPoint(x: size.width - style.cornerRadius, y: 0.75))
            context.setStrokeColor(GridPalette.keycapHighlight.cgColor)
            context.strokePath()
        } else {
            context.setShadow(offset: .zero, blur: 3, color: NSColor.black.cgColor)
        }
        context.translateBy(x: textOrigin.x, y: textOrigin.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }

    // MARK: - Private

    private let style: GridKeycapStyle
    private let line: CTLine
    private let textOrigin: CGPoint
    private let path: CGPath?
}

// MARK: - GridKeycapCache

/// Prepared keycaps per (text, style). Labels come from the keyboard layout, so the set is small and stable.
@MainActor
final class GridKeycapCache {
    // MARK: - Internal

    func keycap(_ text: String, _ style: GridKeycapStyle) -> GridKeycapDrawing {
        let key = Key(text: text, style: style)
        if let cached = keycaps[key] {
            return cached
        }
        let drawing = GridKeycapDrawing(text: text, style: style)
        keycaps[key] = drawing
        return drawing
    }

    func removeAll() {
        keycaps.removeAll()
    }

    // MARK: - Private

    private struct Key: Hashable {
        let text: String
        let style: GridKeycapStyle
    }

    private var keycaps: [Key: GridKeycapDrawing] = [:]
}
