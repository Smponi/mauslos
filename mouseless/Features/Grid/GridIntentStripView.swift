//
//  GridIntentStripView.swift
//  mouseless
//
//  The intent strip under a chosen Grid cell: "␣ Click · ⌃ Right-click · ⌘ ⌘-click", the active one in orange.
//  Text is laid out once per strip value; a modifier change only swaps which segment is filled.
//

import AppKit
import CoreText

// MARK: - GridIntentStripView

final class GridIntentStripView: NSView {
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

    /// Room around the strip for its shadow; the strip itself starts at (margin, margin).
    static let margin: CGFloat = 12

    override var isFlipped: Bool {
        true
    }

    override var isOpaque: Bool {
        false
    }

    /// Size of the strip without the shadow margin.
    private(set) var stripSize = CGSize.zero

    override func draw(_: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        let body = CGRect(origin: CGPoint(x: Self.margin, y: Self.margin), size: stripSize)
        let path = CGPath(roundedRect: body, cornerWidth: 10, cornerHeight: 10, transform: nil)
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -6),
            blur: 20,
            color: NSColor.black.withAlphaComponent(0.35).cgColor
        )
        context.addPath(path)
        context.setFillColor(NSColor(white: 0.11, alpha: opaque ? 1 : 0.9).cgColor)
        context.fillPath()
        context.restoreGState()
        context.addPath(path)
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.6).cgColor)
        context.setLineWidth(0.5)
        context.strokePath()

        var x = body.minX + Self.padding
        for segment in segments {
            let frame = CGRect(x: x, y: body.minY + Self.padding, width: segment.width, height: Self.segmentHeight)
            segment.draw(in: frame, context: context)
            x += segment.width + Self.gap
        }
    }

    func update(_ strip: GridIntentStrip) {
        guard strip != self.strip else {
            return
        }
        self.strip = strip
        segments = strip.segments.map { segment in
            if let cached = prepared[segment] {
                return cached
            }
            let drawing = PreparedSegment(segment)
            prepared[segment] = drawing
            return drawing
        }
        let width = segments.reduce(Self.padding * 2) { $0 + $1.width } + Self.gap * CGFloat(max(0, segments.count - 1))
        stripSize = CGSize(width: ceil(width), height: Self.segmentHeight + Self.padding * 2)
        setFrameSize(NSSize(width: stripSize.width + Self.margin * 2, height: stripSize.height + Self.margin * 2))
        needsDisplay = true
    }

    // MARK: - Private

    private static let padding: CGFloat = 3
    private static let gap: CGFloat = 2
    private static let segmentHeight: CGFloat = 22

    private var strip: GridIntentStrip?
    private var segments: [PreparedSegment] = []
    private var prepared: [GridIntentStrip.Segment: PreparedSegment] = [:]
}

// MARK: - PreparedSegment

/// One "[key] title" segment with its text laid out.
private final class PreparedSegment {
    // MARK: - Lifecycle

    init(_ segment: GridIntentStrip.Segment) {
        isActive = segment.isActive
        let ink: NSColor = segment.isActive ? NSColor.black.withAlphaComponent(0.88) : .white
        key = Self.line(
            segment.key,
            NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            segment.isActive ? ink : NSColor.white.withAlphaComponent(0.8)
        )
        title = Self.line(
            segment.title,
            NSFont.systemFont(ofSize: 12, weight: .medium),
            segment.isActive ? ink : NSColor.white.withAlphaComponent(0.55)
        )
        keyWidth = max(16, ceil(CTLineGetTypographicBounds(key, nil, nil, nil)) + 6)
        let titleWidth = ceil(CTLineGetTypographicBounds(title, nil, nil, nil))
        width = 4 + keyWidth + 5 + titleWidth + 7
    }

    // MARK: - Internal

    let width: CGFloat

    func draw(in frame: CGRect, context: CGContext) {
        if isActive {
            fill(frame, radius: 7, NSColor.systemOrange, context)
        }
        let cap = CGRect(x: frame.minX + 4, y: frame.midY - 8, width: keyWidth, height: 16)
        fill(
            cap,
            radius: 4,
            isActive ? NSColor.black.withAlphaComponent(0.14) : NSColor.white.withAlphaComponent(0.1),
            context
        )
        draw(key, centeredIn: cap, context)
        draw(title, leading: cap.maxX + 5, midY: frame.midY, context)
    }

    // MARK: - Private

    private let isActive: Bool
    private let key: CTLine
    private let title: CTLine
    private let keyWidth: CGFloat

    private static func line(_ text: String, _ font: NSFont, _ color: NSColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color]
        ))
    }

    private func fill(_ rect: CGRect, radius: CGFloat, _ color: NSColor, _ context: CGContext) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    private func draw(_ line: CTLine, centeredIn rect: CGRect, _ context: CGContext) {
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        draw(line, leading: rect.midX - width / 2, midY: rect.midY, context)
    }

    /// Flipped context: baseline from the line's own ascent/descent so the text sits optically centered.
    private func draw(_ line: CTLine, leading x: CGFloat, midY: CGFloat, _ context: CGContext) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        context.saveGState()
        context.translateBy(x: x, y: midY + (ascent - descent) / 2)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
