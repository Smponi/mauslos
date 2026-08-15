//
//  GridOverlayView.swift
//  mouseless
//
//  Optimized SwiftUI views for Grid Mode overlay.
//  Uses Canvas for efficient cell rendering (no 600 individual views).
//

import SwiftUI

// MARK: - GridOverlayState

/// Observable state for grid overlay - enables efficient SwiftUI updates
@Observable
final class GridOverlayState {
    var state: GridModeState = .selectingColumn
    var selectedColumn: Int?
    var selectedRow: Int?
    var isVisible = false
}

// MARK: - GridOverlayView

struct GridOverlayView: View {
    @Bindable var stateObject: GridOverlayState

    let layout: CachedGridLayout

    var body: some View {
        ZStack {
            // Layer 1: Canvas for all colored cells (single draw call)
            CellBackgroundCanvas(
                layout: layout,
                state: stateObject.state,
                selectedColumn: stateObject.selectedColumn
            )

            // Layer 2: Glass highlight (only when needed)
            switch stateObject.state {
            case let .selectingCell(col):
                ColumnGlassHighlight(column: col, layout: layout)

            case let .cellSelected(col, row):
                CellGlassHighlight(column: col, row: row, layout: layout)

            default:
                EmptyView()
            }

            // Layer 3: Labels (Canvas-based for performance)
            switch stateObject.state {
            case .selectingColumn:
                CellLabelsCanvas(layout: layout, selectedColumn: nil)

            case let .selectingCell(col):
                CellLabelsCanvas(layout: layout, selectedColumn: col)

            case let .cellSelected(col, row):
                SubCellLabelsView(column: col, row: row, layout: layout)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - CellBackgroundCanvas

struct CellBackgroundCanvas: View {
    // MARK: - Internal

    let layout: CachedGridLayout
    let state: GridModeState
    let selectedColumn: Int?

    var body: some View {
        Canvas { context, _ in
            for cell in layout.cells {
                let rect = CGRect(
                    x: cell.frame.minX,
                    y: cell.frame.minY,
                    width: cell.frame.width - 1,
                    height: cell.frame.height - 1
                )

                let color = cellColor(for: cell)
                context.fill(Path(rect), with: .color(color))
            }
        }
    }

    // MARK: - Private

    private func cellColor(for cell: CachedCellData) -> Color {
        switch state {
        case .selectingColumn:
            layout.columnColors[cell.column].opacity(cell.colorOpacity)

        case let .selectingCell(selectedCol):
            if cell.column == selectedCol {
                layout.columnColors[cell.column].opacity(cell.colorOpacity)
            } else {
                GridColors.fadedColor
            }

        case let .cellSelected(selectedCol, selectedRow):
            if cell.column == selectedCol && cell.row == selectedRow {
                GridColors.selectedColor.opacity(0.6)
            } else {
                GridColors.fadedColor
            }
        }
    }
}

// MARK: - CellLabelsCanvas

struct CellLabelsCanvas: View {
    // MARK: - Internal

    let layout: CachedGridLayout
    let selectedColumn: Int?

    var body: some View {
        Canvas { context, size in
            let fontSize = min(layout.cellHeight * 0.6, 14)

            for cell in layout.cells {
                // Skip cells in non-selected columns when a column is selected
                if let selected = selectedColumn, cell.column != selected {
                    continue
                }

                let columnLabel = cache.columnLabels[cell.column]
                let rowLabel = cache.cellLabels[cell.row]
                let fullLabel = columnLabel + rowLabel

                // Resolve text for drawing
                let text = Text(fullLabel)
                    .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)

                let resolved = context.resolve(text)
                let textSize = resolved.measure(in: size)

                let point = CGPoint(
                    x: cell.center.x - textSize.width / 2,
                    y: cell.center.y - textSize.height / 2
                )

                // Draw shadow
                context.drawLayer { shadowCtx in
                    shadowCtx.opacity = 0.5
                    shadowCtx.addFilter(.blur(radius: 2))
                    shadowCtx.draw(resolved, at: CGPoint(x: point.x, y: point.y + 1))
                }

                // Draw text
                context.draw(resolved, at: point)
            }
        }
    }

    // MARK: - Private

    private let cache = GridLayoutCache.shared
}

// MARK: - ColumnGlassHighlight

struct ColumnGlassHighlight: View {
    let column: Int
    let layout: CachedGridLayout

    var body: some View {
        let x = CGFloat(column) * layout.cellWidth

        GlassEffectContainer(spacing: 0) {
            Rectangle()
                .fill(.clear)
                .frame(width: layout.cellWidth, height: layout.screenSize.height)
                .glassEffect(
                    .regular.tint(layout.columnTintColors[column]).interactive(),
                    in: .rect(cornerRadius: 4)
                )
                .position(x: x + layout.cellWidth / 2, y: layout.screenSize.height / 2)
        }
    }
}

// MARK: - CellGlassHighlight

struct CellGlassHighlight: View {
    let column: Int
    let row: Int
    let layout: CachedGridLayout

    var body: some View {
        let x = CGFloat(column) * layout.cellWidth
        let y = CGFloat(row) * layout.cellHeight

        GlassEffectContainer(spacing: 0) {
            Rectangle()
                .fill(.clear)
                .frame(width: layout.cellWidth + 4, height: layout.cellHeight + 4)
                .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 6))
                .position(x: x + layout.cellWidth / 2, y: y + layout.cellHeight / 2)
        }
    }
}

// MARK: - SubCellLabelsView

struct SubCellLabelsView: View {
    // MARK: - Internal

    let column: Int
    let row: Int
    let layout: CachedGridLayout

    var body: some View {
        let cellX = CGFloat(column) * layout.cellWidth
        let cellY = CGFloat(row) * layout.cellHeight

        ZStack {
            // Canvas for 30 sub-cell labels (single draw call)
            SubCellLabelsCanvas(
                cellX: cellX,
                cellY: cellY,
                cellWidth: layout.cellWidth,
                cellHeight: layout.cellHeight
            )

            // Center indicator with glass pill (single view)
            Text("⏎")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.8))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .glassEffect(.regular.interactive(), in: .capsule)
                .position(
                    x: cellX + layout.cellWidth / 2,
                    y: cellY + layout.cellHeight / 2
                )
        }
    }

    // MARK: - Private

    private let cache = GridLayoutCache.shared
}

// MARK: - SubCellLabelsCanvas

struct SubCellLabelsCanvas: View {
    // MARK: - Internal

    let cellX: CGFloat
    let cellY: CGFloat
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        Canvas { context, size in
            let subWidth = cellWidth / 10
            let subHeight = cellHeight / 3
            let fontSize = min(subHeight * 0.5, min(subWidth * 0.5, 10))

            for index in 0..<30 {
                let subRow = index / 10
                let subCol = index % 10
                let label = cache.cellLabels[index]

                let text = Text(label)
                    .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))

                let resolved = context.resolve(text)
                let textSize = resolved.measure(in: size)

                let x = cellX + CGFloat(subCol) * subWidth + subWidth / 2 - textSize.width / 2
                let y = cellY + CGFloat(subRow) * subHeight + subHeight / 2 - textSize.height / 2

                // Shadow
                context.drawLayer { shadowCtx in
                    shadowCtx.opacity = 0.8
                    shadowCtx.addFilter(.blur(radius: 1))
                    shadowCtx.draw(resolved, at: CGPoint(x: x, y: y + 0.5))
                }

                // Text
                context.draw(resolved, at: CGPoint(x: x, y: y))
            }
        }
    }

    // MARK: - Private

    private let cache = GridLayoutCache.shared
}

// MARK: - Previews

#Preview("Selecting Column") {
    if let key = GridLayoutCacheKey(screenSize: CGSize(width: 1920, height: 1080), columns: 10, rows: 30) {
        let layout = GridLayoutCache.shared.layout(for: key)
        let state = makePreviewState(state: .selectingColumn)

        GridOverlayView(stateObject: state, layout: layout)
            .frame(width: 960, height: 540)
            .background(Color.black.opacity(0.3))
    }
}

#Preview("Selecting Cell") {
    if let key = GridLayoutCacheKey(screenSize: CGSize(width: 1920, height: 1080), columns: 10, rows: 30) {
        let layout = GridLayoutCache.shared.layout(for: key)
        let state = makePreviewState(state: .selectingCell(column: 3), selectedColumn: 3)

        GridOverlayView(stateObject: state, layout: layout)
            .frame(width: 960, height: 540)
            .background(Color.black.opacity(0.3))
    }
}

private func makePreviewState(state: GridModeState, selectedColumn: Int? = nil) -> GridOverlayState {
    let previewState = GridOverlayState()
    previewState.state = state
    previewState.selectedColumn = selectedColumn
    return previewState
}
