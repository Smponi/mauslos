//
//  GridLayoutCacheTests.swift
//  mouselessTests
//
//  Deterministic cache identity, ownership, and compatibility regressions.
//

import CoreGraphics
@testable import mouseless
import XCTest

@MainActor
final class GridLayoutCacheTests: XCTestCase {
    func testIdenticalKeyBuildsOnceThenHits() throws {
        let cache = GridLayoutCache()
        let key = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))

        let first = cache.layout(for: key)
        let second = cache.layout(for: key)

        XCTAssertEqual(first.cells.count, second.cells.count)
        XCTAssertEqual(cache.metrics, GridLayoutCacheMetrics(
            hits: 1,
            misses: 1,
            builds: 1,
            invalidations: 0,
            entryCount: 1
        ))
    }

    func testCacheKeyIdentityIncludesColumnCount() throws {
        let tenColumns = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let nineColumns = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 9,
            rows: 30
        ))

        XCTAssertNotEqual(tenColumns, nineColumns)
    }

    func testCacheKeyIdentityIncludesRowCount() throws {
        let thirtyRows = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let twentyNineRows = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 29
        ))

        XCTAssertNotEqual(thirtyRows, twentyNineRows)
    }

    func testDifferentKeysRemainIndependent() throws {
        let cache = GridLayoutCache()
        let tenColumns = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let nineColumns = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 9,
            rows: 30
        ))

        let first = cache.layout(for: tenColumns)
        let second = cache.layout(for: nineColumns)
        _ = cache.layout(for: tenColumns)

        XCTAssertEqual(first.columns, 10)
        XCTAssertEqual(second.columns, 9)
        XCTAssertEqual(cache.metrics.builds, 2)
        XCTAssertEqual(cache.metrics.hits, 1)
        XCTAssertEqual(cache.metrics.entryCount, 2)
    }

    func testInvalidateRemovesAllEntriesAndNextRequestBuildsOnce() throws {
        let cache = GridLayoutCache()
        let firstKey = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let secondKey = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1440, height: 900),
            columns: 10,
            rows: 30
        ))
        _ = cache.layout(for: firstKey)
        _ = cache.layout(for: secondKey)

        cache.invalidateCache()
        XCTAssertEqual(cache.metrics.entryCount, 0)

        _ = cache.layout(for: firstKey)
        _ = cache.layout(for: firstKey)

        XCTAssertEqual(cache.metrics.builds, 3)
        XCTAssertEqual(cache.metrics.hits, 1)
        XCTAssertEqual(cache.metrics.invalidations, 1)
        XCTAssertEqual(cache.metrics.entryCount, 1)
    }

    func testGetInvalidateGetOrderRebuildsAfterInvalidation() throws {
        let cache = GridLayoutCache()
        let key = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))

        _ = cache.layout(for: key)
        cache.invalidateCache()
        _ = cache.layout(for: key)

        XCTAssertEqual(cache.metrics.builds, 2)
        XCTAssertEqual(cache.metrics.misses, 2)
        XCTAssertEqual(cache.metrics.hits, 0)
        XCTAssertEqual(cache.metrics.invalidations, 1)
        XCTAssertEqual(cache.metrics.entryCount, 1)
    }

    func testOverlappingRequestsForSameKeyBuildExactlyOnce() async throws {
        let cache = GridLayoutCache()
        let key = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))

        let cellCounts = await withTaskGroup(of: Int.self, returning: [Int].self) { group in
            for _ in 0..<32 {
                group.addTask {
                    await cache.layout(for: key).cells.count
                }
            }

            var results: [Int] = []
            for await result in group {
                results.append(result)
            }
            return results
        }

        XCTAssertEqual(cellCounts, Array(repeating: 300, count: 32))
        XCTAssertEqual(cache.metrics.builds, 1)
        XCTAssertEqual(cache.metrics.misses, 1)
        XCTAssertEqual(cache.metrics.hits, 31)
    }

    func testKeyAcceptsOnlyFinitePositiveScreenAndPaletteBackedDimensions() throws {
        let minimum = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1, height: 1),
            columns: 1,
            rows: 1
        ))
        let maximum = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))

        XCTAssertNil(GridLayoutCacheKey(screenSize: .zero, columns: 10, rows: 30))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: CGFloat.infinity, height: 1), columns: 10, rows: 30))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: CGFloat.nan, height: 1), columns: 10, rows: 30))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: 1, height: 1), columns: 0, rows: 30))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: 1, height: 1), columns: 11, rows: 30))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: 1, height: 1), columns: 10, rows: 0))
        XCTAssertNil(GridLayoutCacheKey(screenSize: CGSize(width: 1, height: 1), columns: 10, rows: 31))

        let cache = GridLayoutCache()
        let minimumLayout = cache.layout(for: minimum)
        let maximumLayout = cache.layout(for: maximum)
        XCTAssertEqual(minimumLayout.cells.count, 1)
        XCTAssertEqual(minimumLayout.columnColors.count, 1)
        XCTAssertEqual(maximumLayout.cells.count, 300)
        XCTAssertEqual(maximumLayout.columnColors.count, GridColors.columnBaseColors.count)
    }

    func testDefaultLayoutPreservesCellsGeometryLabelsAndColors() throws {
        let cache = GridLayoutCache()
        let key = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))

        let layout = cache.layout(for: key)

        XCTAssertEqual(layout.cells.count, 300)
        XCTAssertEqual(layout.cellWidth, 192)
        XCTAssertEqual(layout.cellHeight, 36)
        XCTAssertEqual(layout.cell(column: 0, row: 0)?.frame, CGRect(x: 0, y: 0, width: 192, height: 36))
        XCTAssertEqual(layout.cell(column: 0, row: 0)?.center, CGPoint(x: 96, y: 18))
        XCTAssertEqual(layout.cell(column: 9, row: 29)?.frame, CGRect(x: 1728, y: 1044, width: 192, height: 36))
        XCTAssertEqual(layout.cell(column: 9, row: 29)?.center, CGPoint(x: 1824, y: 1062))
        XCTAssertEqual(cache.columnLabels, (0..<10).map { GridKeyMapping.columnCharacter($0) })
        XCTAssertEqual(cache.cellLabels, (0..<30).map { GridKeyMapping.cellCharacter($0) })
        XCTAssertEqual(layout.columnColors, GridColors.columnBaseColors)
        XCTAssertEqual(layout.columnTintColors, (0..<10).map { GridColors.columnTintColor(column: $0) })
    }

    func testScreenSizeChangeUsesASeparateKeyAndCorrectGeometry() throws {
        let cache = GridLayoutCache()
        let fullHD = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let scaled = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1440, height: 900),
            columns: 10,
            rows: 30
        ))

        let first = cache.layout(for: fullHD)
        let second = cache.layout(for: scaled)
        let firstAgain = cache.layout(for: fullHD)

        XCTAssertEqual(first.cellWidth, 192)
        XCTAssertEqual(first.cellHeight, 36)
        XCTAssertEqual(second.cellWidth, 144)
        XCTAssertEqual(second.cellHeight, 30)
        XCTAssertEqual(firstAgain.cellWidth, first.cellWidth)
        XCTAssertEqual(cache.metrics.builds, 2)
        XCTAssertEqual(cache.metrics.hits, 1)
        XCTAssertEqual(cache.metrics.entryCount, 2)
    }

    func testSameScreenAndColumnsWithDifferentRowsDoNotShareLayout() throws {
        let cache = GridLayoutCache()
        let thirtyRows = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 30
        ))
        let twentyRows = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1920, height: 1080),
            columns: 10,
            rows: 20
        ))

        let first = cache.layout(for: thirtyRows)
        let second = cache.layout(for: twentyRows)

        XCTAssertEqual(first.cells.count, 300)
        XCTAssertEqual(first.cellHeight, 36)
        XCTAssertEqual(second.cells.count, 200)
        XCTAssertEqual(second.cellHeight, 54)
        XCTAssertEqual(cache.metrics.builds, 2)
        XCTAssertEqual(cache.metrics.entryCount, 2)
    }
}
