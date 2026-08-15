//
//  GridLayoutCache.swift
//  mouseless
//
//  Pre-computed grid layout data for energy-efficient rendering.
//  Caches labels and positions per validated geometry key.
//

import CoreGraphics
import Foundation
import SwiftUI

// MARK: - GridLayoutCacheKey

/// Complete identity of one immutable Grid layout.
struct GridLayoutCacheKey: Hashable {
    // MARK: - Lifecycle

    init?(screenSize: CGSize, columns: Int, rows: Int) {
        let maximumColumns = min(GridKeyMapping.columnKeyCodes.count, GridColors.columnBaseColors.count)
        let maximumRows = GridKeyMapping.cellKeyCodes.count
        guard screenSize.width.isFinite,
              screenSize.height.isFinite,
              screenSize.width > 0,
              screenSize.height > 0,
              (1...maximumColumns).contains(columns),
              (1...maximumRows).contains(rows)
        else {
            return nil
        }

        self.screenSize = screenSize
        self.columns = columns
        self.rows = rows
    }

    // MARK: - Internal

    let screenSize: CGSize
    let columns: Int
    let rows: Int
}

// MARK: - GridLayoutCacheMetrics

/// Count-only cache evidence for deterministic tests and diagnostics.
struct GridLayoutCacheMetrics: Equatable {
    let hits: Int
    let misses: Int
    let builds: Int
    let invalidations: Int
    let entryCount: Int
}

// MARK: - GridLayoutCache

/// MainActor-owned, atomic cache of immutable Grid layouts.
@MainActor
final class GridLayoutCache {
    // MARK: - Lifecycle

    init() {
        // Pre-compute all labels at init (keyboard layout doesn't change)
        columnLabels = (0..<10).map { GridKeyMapping.columnCharacter($0) }
        cellLabels = (0..<30).map { GridKeyMapping.cellCharacter($0) }
    }

    // MARK: - Internal

    static let shared = GridLayoutCache()

    // Pre-computed labels (never change)
    let columnLabels: [String]
    let cellLabels: [String]

    var metrics: GridLayoutCacheMetrics {
        GridLayoutCacheMetrics(
            hits: hitCount,
            misses: missCount,
            builds: buildCount,
            invalidations: invalidationCount,
            entryCount: cachedLayouts.count
        )
    }

    /// Atomically get or insert the immutable layout for a complete key.
    func layout(for key: GridLayoutCacheKey) -> CachedGridLayout {
        if let cached = cachedLayouts[key] {
            hitCount += 1
            return cached
        }

        missCount += 1
        let layout = CachedGridLayout(key: key)
        buildCount += 1
        cachedLayouts[key] = layout

        return layout
    }

    /// Deterministically invalidate every cached layout.
    func invalidateCache() {
        cachedLayouts.removeAll()
        invalidationCount += 1
    }

    // MARK: - Private

    private var cachedLayouts: [GridLayoutCacheKey: CachedGridLayout] = [:]
    private var hitCount = 0
    private var missCount = 0
    private var buildCount = 0
    private var invalidationCount = 0
}

// MARK: - CachedGridLayout

/// Pre-computed layout for one validated screen-size and dimension key.
struct CachedGridLayout {
    // MARK: - Lifecycle

    fileprivate init(key: GridLayoutCacheKey) {
        screenSize = key.screenSize
        columns = key.columns
        rows = key.rows
        cellWidth = key.screenSize.width / CGFloat(key.columns)
        cellHeight = key.screenSize.height / CGFloat(key.rows)

        // Pre-compute column colors
        columnColors = (0..<key.columns).map { GridColors.columnBaseColors[$0] }
        columnTintColors = (0..<key.columns).map { GridColors.columnTintColor(column: $0) }

        // Pre-compute all cell data
        var cellData: [CachedCellData] = []
        cellData.reserveCapacity(key.columns * key.rows)

        for col in 0..<key.columns {
            for row in 0..<key.rows {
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

        cells = cellData
    }

    // MARK: - Internal

    let screenSize: CGSize
    let columns: Int
    let rows: Int
    let cellWidth: CGFloat
    let cellHeight: CGFloat

    /// Pre-computed cell data
    let cells: [CachedCellData]

    // Pre-computed colors per column
    let columnColors: [Color]
    let columnTintColors: [Color]

    /// Get cell data by index
    func cell(column: Int, row: Int) -> CachedCellData? {
        let index = column * rows + row
        guard index >= 0, index < cells.count else {
            return nil
        }
        return cells[index]
    }

    /// Get all cells in a column
    func cellsInColumn(_ column: Int) -> [CachedCellData] {
        guard column >= 0, column < columns else {
            return []
        }
        let start = column * rows
        let end = start + rows
        return Array(cells[start..<end])
    }
}

// MARK: - CachedCellData

/// Pre-computed data for a single cell
struct CachedCellData {
    let column: Int
    let row: Int
    let center: CGPoint
    let frame: CGRect
    let colorOpacity: Double
}

// MARK: - CachedSubCellLayout

/// Pre-computed sub-cell layout (for fine positioning)
struct CachedSubCellLayout {
    // MARK: - Lifecycle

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

    // MARK: - Internal

    let positions: [CGPoint] // 30 sub-positions within a cell
}
