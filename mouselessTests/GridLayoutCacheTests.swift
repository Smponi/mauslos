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
