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
            screenSize: CGSize(width: 1_920, height: 1_080),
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
            screenSize: CGSize(width: 1_920, height: 1_080),
            columns: 10,
            rows: 30
        ))
        let nineColumns = try XCTUnwrap(GridLayoutCacheKey(
            screenSize: CGSize(width: 1_920, height: 1_080),
            columns: 9,
            rows: 30
        ))

        XCTAssertNotEqual(tenColumns, nineColumns)
    }
}
