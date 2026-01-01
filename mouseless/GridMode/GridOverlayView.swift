//
//  GridOverlayView.swift
//  mouseless
//
//  SwiftUI views for Grid Mode overlay - Colorful two-key selection
//

import SwiftUI

struct GridOverlayView: View {
    let config: GridConfiguration
    let state: GridModeState
    let selectedColumn: Int?
    let selectedRow: Int?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Draw all cells
                ForEach(0..<config.columns, id: \.self) { col in
                    ForEach(0..<config.rows, id: \.self) { row in
                        CellView(
                            config: config,
                            column: col,
                            row: row,
                            state: state,
                            selectedColumn: selectedColumn,
                            selectedRow: selectedRow,
                            geometry: geometry
                        )
                    }
                }

                // Cell labels with both characters (column + row)
                if case .selectingColumn = state {
                    CellLabelsView(config: config, selectedColumn: nil, geometry: geometry)
                }

                if case .selectingCell(let col) = state {
                    CellLabelsView(config: config, selectedColumn: col, geometry: geometry)
                }

                // Sub-cell keyboard layout (when cell is selected)
                if case .cellSelected(let col, let row) = state {
                    SubCellLabelsView(config: config, column: col, row: row, geometry: geometry)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Cell View

struct CellView: View {
    let config: GridConfiguration
    let column: Int
    let row: Int
    let state: GridModeState
    let selectedColumn: Int?
    let selectedRow: Int?
    let geometry: GeometryProxy

    var body: some View {
        let cellWidth = geometry.size.width / CGFloat(config.columns)
        let cellHeight = geometry.size.height / CGFloat(config.rows)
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
            // All columns colorful
            return GridColors.cellColor(column: column, row: row)

        case .selectingCell(let selectedCol):
            if column == selectedCol {
                // Selected column stays colorful
                return GridColors.cellColor(column: column, row: row)
            } else {
                // Other columns faded
                return GridColors.fadedColor
            }

        case .cellSelected(let selectedCol, let selectedRow):
            if column == selectedCol && row == selectedRow {
                // Selected cell is blue
                return GridColors.selectedColor.opacity(0.5)
            } else {
                // Everything else faded
                return GridColors.fadedColor
            }
        }
    }
}

// MARK: - Cell Labels (Both column + row characters)

struct CellLabelsView: View {
    let config: GridConfiguration
    let selectedColumn: Int?  // nil = no column selected yet
    let geometry: GeometryProxy

    var body: some View {
        let cellWidth = geometry.size.width / CGFloat(config.columns)
        let cellHeight = geometry.size.height / CGFloat(config.rows)
        let fontSize = min(cellHeight * 0.6, 14)

        ForEach(0..<config.columns, id: \.self) { col in
            ForEach(0..<config.rows, id: \.self) { row in
                let columnChar = GridKeyMapping.columnCharacter(col)
                let rowChar = GridKeyMapping.cellCharacter(row)

                HStack(spacing: 0) {
                    // Column character (faded if column is selected)
                    Text(columnChar)
                        .foregroundColor(.white.opacity(selectedColumn != nil ? 0.5 : 1.0))

                    // Row character (always full opacity when visible)
                    Text(rowChar)
                        .foregroundColor(.white)
                }
                .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                .shadow(color: .black.opacity(0.6), radius: 1)
                .position(
                    x: CGFloat(col) * cellWidth + cellWidth / 2,
                    y: CGFloat(row) * cellHeight + cellHeight / 2
                )
                .opacity(selectedColumn == nil || selectedColumn == col ? 1.0 : 0.0)
            }
        }
    }
}

// MARK: - Sub-Cell Labels (keyboard layout within selected cell)

struct SubCellLabelsView: View {
    let config: GridConfiguration
    let column: Int
    let row: Int
    let geometry: GeometryProxy

    var body: some View {
        let cellWidth = geometry.size.width / CGFloat(config.columns)
        let cellHeight = geometry.size.height / CGFloat(config.rows)
        let cellX = CGFloat(column) * cellWidth
        let cellY = CGFloat(row) * cellHeight

        let subWidth = cellWidth / 10
        let subHeight = cellHeight / 3

        // 3 rows × 10 columns of sub-positions
        ForEach(0..<3, id: \.self) { subRow in
            ForEach(0..<10, id: \.self) { subCol in
                let index = subRow * 10 + subCol
                let char = GridKeyMapping.cellCharacter(index)

                Text(char)
                    .font(.system(size: min(subHeight * 0.5, min(subWidth * 0.5, 10)), weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(color: .black, radius: 1)
                    .position(
                        x: cellX + CGFloat(subCol) * subWidth + subWidth / 2,
                        y: cellY + CGFloat(subRow) * subHeight + subHeight / 2
                    )
            }
        }

        // Center indicator for Space/Enter
        Circle()
            .fill(Color.white.opacity(0.3))
            .frame(width: 8, height: 8)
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
    .background(Color.black)
}

#Preview("Selecting Cell") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .selectingCell(column: 3),
        selectedColumn: 3,
        selectedRow: nil
    )
    .frame(width: 960, height: 540)
    .background(Color.black)
}

#Preview("Cell Selected") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .cellSelected(column: 3, row: 15),
        selectedColumn: 3,
        selectedRow: 15
    )
    .frame(width: 960, height: 540)
    .background(Color.black)
}
