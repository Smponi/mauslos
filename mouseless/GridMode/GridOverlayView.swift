//
//  GridOverlayView.swift
//  mouseless
//
//  SwiftUI views for Grid Mode overlay - Colorful cells with Glass highlights (macOS 26+)
//

import SwiftUI

struct GridOverlayView: View {
    let config: GridConfiguration
    let state: GridModeState
    let selectedColumn: Int?
    let selectedRow: Int?

    var body: some View {
        GeometryReader { geometry in
            let cellWidth = geometry.size.width / CGFloat(config.columns)
            let cellHeight = geometry.size.height / CGFloat(config.rows)

            ZStack {
                // Layer 1: Colored cell backgrounds
                ForEach(0..<config.columns, id: \.self) { col in
                    ForEach(0..<config.rows, id: \.self) { row in
                        ColoredCellView(
                            column: col,
                            row: row,
                            state: state,
                            selectedColumn: selectedColumn,
                            cellWidth: cellWidth,
                            cellHeight: cellHeight
                        )
                    }
                }

                // Layer 2: Glass highlight on selected column/cell
                GlassHighlightLayer(
                    config: config,
                    state: state,
                    selectedColumn: selectedColumn,
                    selectedRow: selectedRow,
                    cellWidth: cellWidth,
                    cellHeight: cellHeight
                )

                // Layer 3: Labels
                if case .selectingColumn = state {
                    CellLabelsView(config: config, selectedColumn: nil, cellWidth: cellWidth, cellHeight: cellHeight)
                }

                if case .selectingCell(let col) = state {
                    CellLabelsView(config: config, selectedColumn: col, cellWidth: cellWidth, cellHeight: cellHeight)
                }

                if case .cellSelected(let col, let row) = state {
                    SubCellLabelsView(column: col, row: row, cellWidth: cellWidth, cellHeight: cellHeight)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Colored Cell Background

struct ColoredCellView: View {
    let column: Int
    let row: Int
    let state: GridModeState
    let selectedColumn: Int?
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        let x = CGFloat(column) * cellWidth
        let y = CGFloat(row) * cellHeight

        Rectangle()
            .fill(cellColor)
            .frame(width: cellWidth - 1, height: cellHeight - 1)
            .position(x: x + cellWidth / 2, y: y + cellHeight / 2)
    }

    private var cellColor: Color {
        switch state {
        case .selectingColumn:
            // Rainbow columns with good visibility
            return GridColors.cellColor(column: column, row: row)

        case .selectingCell(let selectedCol):
            if column == selectedCol {
                return GridColors.cellColor(column: column, row: row)
            } else {
                return GridColors.fadedColor
            }

        case .cellSelected(let selectedCol, let selectedRow):
            if column == selectedCol && row == selectedRow {
                return GridColors.selectedColor.opacity(0.6)
            } else {
                return GridColors.fadedColor
            }
        }
    }
}

// MARK: - Glass Highlight Layer (only for selected elements)

struct GlassHighlightLayer: View {
    let config: GridConfiguration
    let state: GridModeState
    let selectedColumn: Int?
    let selectedRow: Int?
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            switch state {
            case .selectingColumn:
                // No glass highlight in initial state
                EmptyView()

            case .selectingCell(let col):
                // Glass highlight on entire selected column
                let x = CGFloat(col) * cellWidth
                Rectangle()
                    .fill(.clear)
                    .frame(width: cellWidth, height: CGFloat(config.rows) * cellHeight)
                    .glassEffect(.regular.tint(GridColors.columnTintColor(column: col)).interactive(), in: .rect(cornerRadius: 4))
                    .position(x: x + cellWidth / 2, y: CGFloat(config.rows) * cellHeight / 2)

            case .cellSelected(let col, let row):
                // Glass highlight on selected cell only
                let x = CGFloat(col) * cellWidth
                let y = CGFloat(row) * cellHeight
                Rectangle()
                    .fill(.clear)
                    .frame(width: cellWidth + 4, height: cellHeight + 4)
                    .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 6))
                    .position(x: x + cellWidth / 2, y: y + cellHeight / 2)
            }
        }
    }
}

// MARK: - Cell Labels (white text, strong shadow)

struct CellLabelsView: View {
    let config: GridConfiguration
    let selectedColumn: Int?
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        let fontSize = min(cellHeight * 0.6, 14)

        ForEach(0..<config.columns, id: \.self) { col in
            ForEach(0..<config.rows, id: \.self) { row in
                let columnChar = GridKeyMapping.columnCharacter(col)
                let rowChar = GridKeyMapping.cellCharacter(row)

                HStack(spacing: 0) {
                    Text(columnChar)
                        .foregroundColor(.white.opacity(selectedColumn != nil ? 0.5 : 1.0))
                    Text(rowChar)
                        .foregroundColor(.white)
                }
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .shadow(color: .black.opacity(0.8), radius: 1, x: 0, y: 1)
                .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 1)
                .position(
                    x: CGFloat(col) * cellWidth + cellWidth / 2,
                    y: CGFloat(row) * cellHeight + cellHeight / 2
                )
                .opacity(selectedColumn == nil || selectedColumn == col ? 1.0 : 0.0)
            }
        }
    }
}

// MARK: - Sub-Cell Labels

struct SubCellLabelsView: View {
    let column: Int
    let row: Int
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        let cellX = CGFloat(column) * cellWidth
        let cellY = CGFloat(row) * cellHeight
        let subWidth = cellWidth / 10
        let subHeight = cellHeight / 3

        ForEach(0..<3, id: \.self) { subRow in
            ForEach(0..<10, id: \.self) { subCol in
                let index = subRow * 10 + subCol
                let char = GridKeyMapping.cellCharacter(index)

                Text(char)
                    .font(.system(size: min(subHeight * 0.5, min(subWidth * 0.5, 10)), weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.8), radius: 1)
                    .position(
                        x: cellX + CGFloat(subCol) * subWidth + subWidth / 2,
                        y: cellY + CGFloat(subRow) * subHeight + subHeight / 2
                    )
            }
        }

        // Center indicator with glass pill
        Text("⏎")
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white.opacity(0.8))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glassEffect(.regular.interactive(), in: .capsule)
            .position(
                x: cellX + cellWidth / 2,
                y: cellY + cellHeight / 2
            )
    }
}

// MARK: - Previews

#Preview("Selecting Column") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .selectingColumn,
        selectedColumn: nil,
        selectedRow: nil
    )
    .frame(width: 960, height: 540)
    .background(Color.black.opacity(0.3))
}

#Preview("Selecting Cell") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .selectingCell(column: 3),
        selectedColumn: 3,
        selectedRow: nil
    )
    .frame(width: 960, height: 540)
    .background(Color.black.opacity(0.3))
}

#Preview("Cell Selected") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .cellSelected(column: 3, row: 15),
        selectedColumn: 3,
        selectedRow: 15
    )
    .frame(width: 960, height: 540)
    .background(Color.black.opacity(0.3))
}
