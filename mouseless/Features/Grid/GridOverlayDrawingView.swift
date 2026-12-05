//
//  GridOverlayDrawingView.swift
//  mouseless
//
//  The Grid overlay as one backing surface: scrim, hairlines and prepared keycaps, drawn in draw(_:) from a value
//  model. Each step shows only the keys that act now — 30 column keys, then 30 row keys, then a quiet cell.
//

import AppKit

// MARK: - GridOverlayDrawingView

final class GridOverlayDrawingView: NSView {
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

    override func draw(_: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let layout = gridLayout else {
            return
        }
        switch state {
        case .selectingColumn:
            drawColumnStep(layout, in: context)
        case let .selectingCell(column):
            drawRowStep(column: column, layout, in: context)
        case let .cellSelected(column, row):
            drawCellStep(column: column, row: row, layout, in: context)
        }
    }

    func update(state: GridModeState, layout: CachedGridLayout, labels: GridLabels) {
        guard state != self.state || layout.screenSize != gridLayout?.screenSize || labels != self.labels else {
            return
        }
        self.state = state
        gridLayout = layout
        self.labels = labels
        needsDisplay = true
    }

    // MARK: - Private

    /// Rows per keyboard band (Q…P, A…;, Z…/).
    private static let band = 10

    private var state = GridModeState.selectingColumn
    private var gridLayout: CachedGridLayout?
    private var labels = GridLabels(columns: [], rows: [])
    private let keycaps = GridKeycapCache()

    // MARK: Steps

    /// Step 1: a light scrim, column hairlines, the bands, and each column's key in every band.
    private func drawColumnStep(_ layout: CachedGridLayout, in context: CGContext) {
        fill(bounds, alpha: 0.14, except: nil, in: context)
        for column in 1..<layout.columns {
            let x = (CGFloat(column) * layout.cellWidth).rounded()
            pairedLine(from: CGPoint(x: x, y: 0), to: CGPoint(x: x, y: bounds.height), in: context)
        }
        drawBandLines(x: 0, width: bounds.width, layout, in: context)
        let bands = max(1, layout.rows / Self.band)
        for column in 0..<min(layout.columns, labels.columns.count) {
            for band in 0..<bands {
                let rowCenter = CGFloat(band * Self.band) + CGFloat(min(Self.band, layout.rows)) / 2
                let style: GridKeycapStyle = band == bands / 2 ? .large : .ghost
                keycaps.keycap(labels.columns[column], style).draw(
                    center: CGPoint(x: (CGFloat(column) + 0.5) * layout.cellWidth, y: rowCenter * layout.cellHeight),
                    in: context
                )
            }
        }
    }

    /// Step 2: everything but the column dims; its rows get hairlines and their keys.
    private func drawRowStep(column: Int, _ layout: CachedGridLayout, in context: CGContext) {
        let lane = CGRect(x: CGFloat(column) * layout.cellWidth, y: 0, width: layout.cellWidth, height: bounds.height)
        fill(bounds, alpha: 0.48, except: lane, in: context)
        for row in 1..<layout.rows where !row.isMultiple(of: Self.band) {
            line(at: CGFloat(row) * layout.cellHeight, x: lane.minX, width: lane.width, GridPalette.rowLine, context)
        }
        drawBandLines(x: lane.minX, width: lane.width, layout, in: context)
        strokeFrame(
            lane.insetBy(dx: 0.75, dy: 0.75),
            radius: 2,
            color: NSColor.white.withAlphaComponent(0.92),
            width: 1.5,
            in: context
        )
        strokeFrame(lane.insetBy(dx: -0.5, dy: -0.5), radius: 2, color: GridPalette.scrim(0.35), width: 1, in: context)
        for row in 0..<min(layout.rows, labels.rows.count) {
            keycaps.keycap(labels.rows[row], .small).draw(
                center: CGPoint(x: lane.midX, y: (CGFloat(row) + 0.5) * layout.cellHeight),
                in: context
            )
        }
    }

    /// Step 3: the cell is a tiny keyboard. 30 dots where the position keys click, six anchors naming the key rows
    /// at its edges, an orange outline — and nothing else.
    private func drawCellStep(column: Int, row: Int, _ layout: CachedGridLayout, in context: CGContext) {
        guard let cell = layout.cell(column: column, row: row)?.frame else {
            return
        }
        let lane = CGRect(x: cell.minX, y: 0, width: cell.width, height: bounds.height)
        fill(bounds, alpha: 0.36, except: cell, in: context)
        strokeFrame(
            lane.insetBy(dx: 0.5, dy: 0.5),
            radius: 0,
            color: NSColor.white.withAlphaComponent(0.2),
            width: 1,
            in: context
        )

        context.saveGState()
        context.setShadow(offset: .zero, blur: 22, color: GridPalette.accent.withAlphaComponent(0.45).cgColor)
        strokeFrame(cell.insetBy(dx: -1, dy: -1), radius: 4, color: GridPalette.accent, width: 2, in: context)
        context.restoreGState()
        strokeFrame(cell.insetBy(dx: -2.5, dy: -2.5), radius: 5, color: GridPalette.scrim(0.45), width: 1, in: context)

        drawDots(in: cell, context)
        drawAnchors(around: cell, in: context)
    }

    private func drawDots(in cell: CGRect, _ context: CGContext) {
        let columns = 10
        let rows = 3
        context.setFillColor(GridPalette.dot.cgColor)
        context.setStrokeColor(GridPalette.dotEdge.cgColor)
        context.setLineWidth(0.5)
        for index in 0..<(columns * rows) {
            let x = cell.minX + (CGFloat(index % columns) + 0.5) * cell.width / CGFloat(columns)
            let y = cell.minY + (CGFloat(index / columns) + 0.5) * cell.height / CGFloat(rows)
            context.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
        }
        context.drawPath(using: .fillStroke)
    }

    /// Q A Z on the left, P ; / on the right (localized): the first and last key of each keyboard row.
    private func drawAnchors(around cell: CGRect, in context: CGContext) {
        guard labels.rows.count >= 30 else {
            return
        }
        for third in 0..<3 {
            let y = cell.minY + cell.height * (CGFloat(third) + 0.5) / 3
            keycaps.keycap(labels.rows[third * 10], .anchor).draw(center: CGPoint(x: cell.minX - 11, y: y), in: context)
            keycaps.keycap(labels.rows[third * 10 + 9], .anchor)
                .draw(center: CGPoint(x: cell.maxX + 11, y: y), in: context)
        }
    }

    // MARK: Primitives

    /// Dims everything except `hole` (even-odd), so the chosen area keeps its true colours.
    private func fill(_ rect: CGRect, alpha: CGFloat, except hole: CGRect?, in context: CGContext) {
        context.saveGState()
        context.addRect(rect)
        if let hole {
            context.addRect(hole)
        }
        context.setFillColor(GridPalette.scrim(alpha).cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    /// A light hairline with a dark twin one point right: visible on white pages and dark wallpapers alike.
    private func pairedLine(from start: CGPoint, to end: CGPoint, in context: CGContext) {
        context.saveGState()
        context.setLineWidth(1)
        context.setStrokeColor(GridPalette.darkLine.cgColor)
        context.strokeLineSegments(between: [
            CGPoint(x: start.x + 1.5, y: start.y), CGPoint(x: end.x + 1.5, y: end.y),
        ])
        context.setStrokeColor(GridPalette.lightLine.cgColor)
        context.strokeLineSegments(between: [
            CGPoint(x: start.x + 0.5, y: start.y), CGPoint(x: end.x + 0.5, y: end.y),
        ])
        context.restoreGState()
    }

    private func drawBandLines(x: CGFloat, width: CGFloat, _ layout: CachedGridLayout, in context: CGContext) {
        var row = Self.band
        while row < layout.rows {
            line(at: CGFloat(row) * layout.cellHeight, x: x, width: width, GridPalette.bandLine, context)
            row += Self.band
        }
    }

    private func line(at y: CGFloat, x: CGFloat, width: CGFloat, _ color: NSColor, _ context: CGContext) {
        let y = y.rounded() + 0.5
        context.saveGState()
        context.setLineWidth(1)
        context.setStrokeColor(GridPalette.darkLine.cgColor)
        context.strokeLineSegments(between: [CGPoint(x: x, y: y + 1), CGPoint(x: x + width, y: y + 1)])
        context.setStrokeColor(color.cgColor)
        context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y)])
        context.restoreGState()
    }

    private func strokeFrame(
        _ rect: CGRect,
        radius: CGFloat,
        color: NSColor,
        width: CGFloat,
        in context: CGContext
    ) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.strokePath()
    }
}

// MARK: - GridLabels

/// Key labels for the current keyboard layout: 10 column keys, 30 row (and position) keys.
struct GridLabels: Equatable {
    let columns: [String]
    let rows: [String]
}
