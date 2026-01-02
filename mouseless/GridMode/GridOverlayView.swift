//
//  GridOverlayView.swift
//  mouseless
//
//  SwiftUI views for Grid Mode overlay - Liquid Glass design (macOS 26+)
//

import SwiftUI

struct GridOverlayView: View {
    let config: GridConfiguration
    let state: GridModeState
    let selectedColumn: Int?
    let selectedRow: Int?

    var body: some View {
        GeometryReader { geometry in
            // Compute dimensions once for all cells
            let cellWidth = geometry.size.width / CGFloat(config.columns)
            let cellHeight = geometry.size.height / CGFloat(config.rows)

            GlassEffectContainer(spacing: 0) {
                ZStack {
                    // Draw all cells with glass effect
                    ForEach(0..<config.columns, id: \.self) { col in
                        ForEach(0..<config.rows, id: \.self) { row in
                            GlassCellView(
                                column: col,
                                row: row,
                                state: state,
                                selectedColumn: selectedColumn,
                                cellWidth: cellWidth,
                                cellHeight: cellHeight
                            )
                        }
                    }

                    // Cell labels with both characters (column + row)
                    if case .selectingColumn = state {
                        GlassCellLabelsView(config: config, selectedColumn: nil, cellWidth: cellWidth, cellHeight: cellHeight)
                    }

                    if case .selectingCell(let col) = state {
                        GlassCellLabelsView(config: config, selectedColumn: col, cellWidth: cellWidth, cellHeight: cellHeight)
                    }

                    // Sub-cell keyboard layout (when cell is selected)
                    if case .cellSelected(let col, let row) = state {
                        GlassSubCellLabelsView(column: col, row: row, cellWidth: cellWidth, cellHeight: cellHeight)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Glass Cell View

struct GlassCellView: View {
    let column: Int
    let row: Int
    let state: GridModeState
    let selectedColumn: Int?
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
        let x = CGFloat(column) * cellWidth
        let y = CGFloat(row) * cellHeight

        cellContent
            .frame(width: cellWidth - 1, height: cellHeight - 1)
            .position(x: x + cellWidth / 2, y: y + cellHeight / 2)
    }

    @ViewBuilder
    private var cellContent: some View {
        let isVisible = cellVisibility > 0

        if isVisible {
            switch state {
            case .selectingColumn:
                // All columns with tinted glass
                Rectangle()
                    .fill(.clear)
                    .glassEffect(.regular.tint(GridColors.columnTintColor(column: column)), in: .rect(cornerRadius: 2))
                    .opacity(cellVisibility)

            case .selectingCell(let selectedCol):
                if column == selectedCol {
                    // Selected column with interactive glass
                    Rectangle()
                        .fill(.clear)
                        .glassEffect(.regular.tint(GridColors.columnTintColor(column: column)).interactive(), in: .rect(cornerRadius: 2))
                        .opacity(cellVisibility)
                } else {
                    Rectangle()
                        .fill(.clear)
                        .glassEffect(.regular, in: .rect(cornerRadius: 2))
                        .opacity(cellVisibility)
                }

            case .cellSelected(let selectedCol, let selectedRow):
                if column == selectedCol && row == selectedRow {
                    // Selected cell with prominent interactive glass
                    Rectangle()
                        .fill(.clear)
                        .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 2))
                        .opacity(cellVisibility)
                } else {
                    Rectangle()
                        .fill(.clear)
                        .glassEffect(.regular, in: .rect(cornerRadius: 2))
                        .opacity(cellVisibility)
                }
            }
        }
    }

    private var cellVisibility: Double {
        switch state {
        case .selectingColumn:
            return 0.6

        case .selectingCell(let selectedCol):
            return column == selectedCol ? 0.8 : 0.15

        case .cellSelected(let selectedCol, let selectedRow):
            if column == selectedCol && row == selectedRow {
                return 1.0
            } else {
                return 0.1
            }
        }
    }
}

// MARK: - Glass Cell Labels

struct GlassCellLabelsView: View {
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
                    // Column character (faded if column is selected)
                    Text(columnChar)
                        .foregroundStyle(.primary.opacity(selectedColumn != nil ? 0.4 : 1.0))

                    // Row character (always full opacity when visible)
                    Text(rowChar)
                        .foregroundStyle(.primary)
                }
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                .position(
                    x: CGFloat(col) * cellWidth + cellWidth / 2,
                    y: CGFloat(row) * cellHeight + cellHeight / 2
                )
                .opacity(selectedColumn == nil || selectedColumn == col ? 1.0 : 0.0)
            }
        }
    }
}

// MARK: - Glass Sub-Cell Labels

struct GlassSubCellLabelsView: View {
    let column: Int
    let row: Int
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    var body: some View {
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
                    .font(.system(size: min(subHeight * 0.5, min(subWidth * 0.5, 10)), weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.9))
                    .shadow(color: .black.opacity(0.5), radius: 1)
                    .position(
                        x: cellX + CGFloat(subCol) * subWidth + subWidth / 2,
                        y: cellY + CGFloat(subRow) * subHeight + subHeight / 2
                    )
            }
        }

        // Center indicator for Space/Enter with glass pill
        Text("⏎")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary.opacity(0.7))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: .capsule)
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
    .background {
        LinearGradient(
            colors: [.blue.opacity(0.3), .purple.opacity(0.3)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

#Preview("Selecting Cell") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .selectingCell(column: 3),
        selectedColumn: 3,
        selectedRow: nil
    )
    .frame(width: 960, height: 540)
    .background {
        LinearGradient(
            colors: [.blue.opacity(0.3), .purple.opacity(0.3)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

#Preview("Cell Selected") {
    GridOverlayView(
        config: GridConfiguration(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        state: .cellSelected(column: 3, row: 15),
        selectedColumn: 3,
        selectedRow: 15
    )
    .frame(width: 960, height: 540)
    .background {
        LinearGradient(
            colors: [.blue.opacity(0.3), .purple.opacity(0.3)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
