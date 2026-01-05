//
//  GridLayoutCache.swift
//  mouseless
//
//  Pre-computed grid layout data for energy-efficient rendering.
//  Caches labels and positions per screen resolution.
//

import Foundation
import CoreGraphics
import SwiftUI

/// Cached grid layout data - computed once per screen resolution
final class GridLayoutCache {
    static let shared = GridLayoutCache()

    // Pre-computed labels (never change)
    let columnLabels: [String]
    let cellLabels: [String]

    // Cached layout per screen size
    private var cachedLayouts: [CGSize: CachedGridLayout] = [:]
    private let cacheQueue = DispatchQueue(label: "com.mouseless.gridcache", qos: .userInitiated)

    private init() {
        // Pre-compute all labels at init (keyboard layout doesn't change)
        columnLabels = (0..<10).map { GridKeyMapping.columnCharacter($0) }
        cellLabels = (0..<30).map { GridKeyMapping.cellCharacter($0) }
    }

    /// Get or compute cached layout for screen size
    func layout(for screenSize: CGSize, columns: Int = 10, rows: Int = 30) -> CachedGridLayout {
        // Check cache first
        if let cached = cachedLayouts[screenSize] {
            return cached
        }

        // Compute on background queue
        let layout = CachedGridLayout(screenSize: screenSize, columns: columns, rows: rows)

        cacheQueue.async { [weak self] in
            self?.cachedLayouts[screenSize] = layout
        }

        return layout
    }

    /// Invalidate cache (e.g., when resolution changes)
    func invalidateCache() {
        cacheQueue.async { [weak self] in
            self?.cachedLayouts.removeAll()
        }
    }
}

/// Pre-computed layout for a specific screen size
struct CachedGridLayout {
    let screenSize: CGSize
    let columns: Int
    let rows: Int
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    // Pre-computed cell data
    let cells: [CachedCellData]

    // Pre-computed colors per column
    let columnColors: [Color]
    let columnTintColors: [Color]

    init(screenSize: CGSize, columns: Int, rows: Int) {
        self.screenSize = screenSize
        self.columns = columns
        self.rows = rows
        self.cellWidth = screenSize.width / CGFloat(columns)
        self.cellHeight = screenSize.height / CGFloat(rows)

        // Pre-compute column colors
        self.columnColors = (0..<columns).map { GridColors.columnBaseColors[$0] }
        self.columnTintColors = (0..<columns).map { GridColors.columnTintColor(column: $0) }

        // Pre-compute all cell data
        var cellData: [CachedCellData] = []
        cellData.reserveCapacity(columns * rows)

        for col in 0..<columns {
            for row in 0..<rows {
                let x = CGFloat(col) * cellWidth
                let y = CGFloat(row) * cellHeight
                let center = CGPoint(x: x + cellWidth / 2, y: y + cellHeight / 2)
                let frame = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)

                // Row variation for subtle color difference
                let rowVariation = Double(row % 6) * 0.02 - 0.05
                let opacity = 0.4 + rowVariation

                cellData.append(CachedCellData(
                    column: col,
                    row: row,
                    center: center,
                    frame: frame,
                    colorOpacity: opacity
                ))
            }
        }

        self.cells = cellData
    }

    /// Get cell data by index
    func cell(column: Int, row: Int) -> CachedCellData? {
        let index = column * rows + row
        guard index >= 0, index < cells.count else { return nil }
        return cells[index]
    }

    /// Get all cells in a column
    func cellsInColumn(_ column: Int) -> [CachedCellData] {
        guard column >= 0, column < columns else { return [] }
        let start = column * rows
        let end = start + rows
        return Array(cells[start..<end])
    }
}

/// Pre-computed data for a single cell
struct CachedCellData {
    let column: Int
    let row: Int
    let center: CGPoint
    let frame: CGRect
    let colorOpacity: Double
}

/// Pre-computed sub-cell layout (for fine positioning)
struct CachedSubCellLayout {
    let positions: [CGPoint]  // 30 sub-positions within a cell

    init(cellFrame: CGRect) {
        let subWidth = cellFrame.width / 10
        let subHeight = cellFrame.height / 3

        var positions: [CGPoint] = []
        positions.reserveCapacity(30)

        for subRow in 0..<3 {
            for subCol in 0..<10 {
                positions.append(CGPoint(
                    x: cellFrame.minX + CGFloat(subCol) * subWidth + subWidth / 2,
                    y: cellFrame.minY + CGFloat(subRow) * subHeight + subHeight / 2
                ))
            }
        }

        self.positions = positions
    }
}
