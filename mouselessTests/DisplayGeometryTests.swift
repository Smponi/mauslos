import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - DisplayArrangement

/// MacBook-sized primary (1512 × 982) plus one external display, as macOS reports them in `NSScreen.frame`
/// (AppKit, bottom-left origin). `external` is the expected global (top-left origin) frame.
struct DisplayArrangement {
    static let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)

    static let all: [DisplayArrangement] = [
        DisplayArrangement(
            name: "right, same height",
            externalAppKit: CGRect(x: 1512, y: 0, width: 1512, height: 982),
            external: CGRect(x: 1512, y: 0, width: 1512, height: 982)
        ),
        // The review's example: taller display bottom-aligned → 458 pt above the primary's top edge.
        DisplayArrangement(
            name: "right, taller, bottom-aligned",
            externalAppKit: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            external: CGRect(x: 1512, y: -458, width: 2560, height: 1440)
        ),
        DisplayArrangement(
            name: "right, taller, top-aligned",
            externalAppKit: CGRect(x: 1512, y: -458, width: 2560, height: 1440),
            external: CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        ),
        DisplayArrangement(
            name: "above",
            externalAppKit: CGRect(x: -524, y: 982, width: 2560, height: 1440),
            external: CGRect(x: -524, y: -1440, width: 2560, height: 1440)
        ),
        DisplayArrangement(
            name: "below",
            externalAppKit: CGRect(x: -524, y: -1440, width: 2560, height: 1440),
            external: CGRect(x: -524, y: 982, width: 2560, height: 1440)
        ),
        DisplayArrangement(
            name: "diagonal, above-left (corner contact)",
            externalAppKit: CGRect(x: -2560, y: 982, width: 2560, height: 1440),
            external: CGRect(x: -2560, y: -1440, width: 2560, height: 1440)
        ),
        DisplayArrangement(
            name: "left, negative origin, non-Retina",
            externalAppKit: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            external: CGRect(x: -1920, y: -98, width: 1920, height: 1080),
            externalScale: 1
        ),
    ]

    let name: String
    let externalAppKit: CGRect
    let external: CGRect
    var externalScale: CGFloat = 2

    var geometry: DisplayGeometry {
        DisplayGeometry(screens: [
            DisplayGeometry.ScreenDescription(id: 1, appKitFrame: Self.primary, maximumFramesPerSecond: 120),
            DisplayGeometry.ScreenDescription(
                id: 2, appKitFrame: externalAppKit, backingScaleFactor: externalScale, maximumFramesPerSecond: 60
            ),
        ])
    }

    var externalDisplay: DisplayGeometry.Display? {
        geometry.display(withID: 2)
    }
}

// MARK: - DisplayGeometryTests

final class DisplayGeometryTests: XCTestCase {
    // MARK: - Internal

    // MARK: - Conversion

    func testExternalFrameIsConvertedToGlobalSpace() throws {
        for arrangement in DisplayArrangement.all {
            let external = try XCTUnwrap(arrangement.externalDisplay, arrangement.name)
            XCTAssertEqual(external.frame.cgRect, arrangement.external, arrangement.name)
            XCTAssertEqual(external.appKitFrame.cgRect, arrangement.externalAppKit, arrangement.name)
            XCTAssertEqual(arrangement.geometry.primary?.frame.cgRect, DisplayArrangement.primary, arrangement.name)
        }
    }

    func testPointConversionRoundTripsAndFlipsAroundThePrimaryDisplay() {
        let geometry = DisplayArrangement.all[1].geometry
        let appKit = AppKitPoint(x: 2000, y: 1200)

        let global = geometry.globalPoint(appKit)

        XCTAssertEqual(global, GlobalPoint(x: 2000, y: -218))
        XCTAssertEqual(geometry.appKitPoint(global), appKit)
        XCTAssertEqual(
            geometry.appKitRect(geometry.globalRect(AppKitRect(appKit: DisplayArrangement.primary))).cgRect,
            DisplayArrangement.primary
        )
    }

    func testBackingScaleDoesNotChangePointGeometry() throws {
        let arrangement = try XCTUnwrap(DisplayArrangement.all.last)
        let external = try XCTUnwrap(arrangement.externalDisplay)

        XCTAssertEqual(external.backingScaleFactor, 1)
        XCTAssertEqual(arrangement.geometry.primary?.backingScaleFactor, 2)
        XCTAssertEqual(external.frame.width, 1920)
    }

    // MARK: - Clamp

    func testClampKeepsPointsOnEveryDisplay() throws {
        for arrangement in DisplayArrangement.all {
            let external = try XCTUnwrap(arrangement.externalDisplay)
            let inside = GlobalPoint(x: external.frame.cgRect.midX, y: external.frame.cgRect.minY + 5)
            XCTAssertEqual(arrangement.geometry.clamp(inside), inside, arrangement.name)
        }
    }

    func testClampMovesOffDisplayPointsOntoTheNearestDisplayEdge() throws {
        for arrangement in DisplayArrangement.all {
            let external = try XCTUnwrap(arrangement.externalDisplay).frame.cgRect
            // Far beyond the external display's outer corner.
            let outside = GlobalPoint(
                x: external.midX < 0 ? external.minX - 300 : external.maxX + 300,
                y: external.midY < 0 ? external.minY - 300 : external.maxY + 300
            )
            let expected = GlobalPoint(
                x: external.midX < 0 ? external.minX : external.maxX - 1,
                y: external.midY < 0 ? external.minY : external.maxY - 1
            )
            XCTAssertEqual(arrangement.geometry.clamp(outside), expected, arrangement.name)
        }
    }

    /// Regression (Paket 03): global points were clamped against AppKit frames, so a display above the primary
    /// (negative global y) was unreachable.
    func testDisplayAboveThePrimaryIsReachable() {
        let geometry = DisplayArrangement.all[3].geometry
        let onUpperDisplay = GlobalPoint(x: 700, y: -700)

        XCTAssertEqual(geometry.clamp(onUpperDisplay), onUpperDisplay)
    }

    // MARK: - Edge transitions

    func testStepsCrossSharedEdgesInEveryArrangement() throws {
        for arrangement in DisplayArrangement.all {
            let geometry = arrangement.geometry
            let external = try XCTUnwrap(arrangement.externalDisplay).frame
            let shared = DisplayArrangement.primary.intersection(external.cgRect.insetBy(dx: -1, dy: -1))
            // Start on the primary next to the shared edge (or corner), step 20 pt towards the external display.
            let origin = GlobalPoint(
                x: min(max(shared.midX, 10), DisplayArrangement.primary.maxX - 11),
                y: min(max(shared.midY, 10), DisplayArrangement.primary.maxY - 11)
            )
            let direction = CGVector(
                dx: external.cgRect.midX > DisplayArrangement.primary.maxX ? 1
                    : (external.cgRect.maxX <= 0 ? -1 : 0),
                dy: external.cgRect.midY > DisplayArrangement.primary.maxY ? 1
                    : (external.cgRect.maxY <= 0 ? -1 : 0)
            )
            var point = origin
            for _ in 0..<5 {
                point = geometry.step(from: point, by: CGVector(dx: direction.dx * 20, dy: direction.dy * 20))
            }
            XCTAssertTrue(external.contains(point), "\(arrangement.name): ended at \(point)")
        }
    }

    func testStepIntoTheVoidSlidesAlongTheHomeEdgeInsteadOfJumping() {
        // External right, taller, bottom-aligned: above the primary is void, the external display is close by.
        let geometry = DisplayArrangement.all[1].geometry
        var point = GlobalPoint(x: 1400, y: 10)

        for _ in 0..<50 {
            point = geometry.step(from: point, by: CGVector(dx: 0, dy: -20))
        }

        XCTAssertEqual(point, GlobalPoint(x: 1400, y: 0))
    }

    func testStepCrossesSubPointSeams() {
        let geometry = DisplayGeometry(appKitFrames: [
            CGRect(x: 0, y: 0, width: 1000, height: 800),
            CGRect(x: 1000.5, y: 0, width: 1000, height: 800),
        ])

        let point = geometry.step(from: GlobalPoint(x: 999.5, y: 400), by: CGVector(dx: 0.8, dy: 0))

        XCTAssertEqual(point, GlobalPoint(x: 1000.5, y: 400))
    }

    // MARK: - Grid

    func testGridCellCentersAreGlobalPointsOnTheTargetDisplay() throws {
        for arrangement in DisplayArrangement.all {
            let external = try XCTUnwrap(arrangement.externalDisplay)
            let config = GridConfiguration(display: external)
            let frame = arrangement.external

            try assertPoint(
                config.cellCenter(column: 0, row: 0),
                GlobalPoint(x: frame.minX + frame.width / 20, y: frame.minY + frame.height / 60),
                arrangement.name
            )
            try assertPoint(
                config.cellCenter(column: 9, row: 29),
                GlobalPoint(x: frame.maxX - frame.width / 20, y: frame.maxY - frame.height / 60),
                arrangement.name
            )
            XCTAssertEqual(config.windowFrame.cgRect, arrangement.externalAppKit, arrangement.name)
        }
    }

    /// Regression for the review's example: the old AppKit-space computation put the top-left cell 458 pt too low.
    func testGridTopLeftCellOnBottomAlignedTallerDisplay() throws {
        let external = try XCTUnwrap(DisplayArrangement.all[1].externalDisplay)

        let center = try XCTUnwrap(GridConfiguration(display: external).cellCenter(column: 0, row: 0))

        XCTAssertEqual(center, GlobalPoint(x: 1640, y: -434))
    }

    func testGridSubPositionIsInsideItsCell() throws {
        let external = try XCTUnwrap(DisplayArrangement.all[3].externalDisplay)
        let config = GridConfiguration(display: external)

        try assertPoint(
            config.positionInCell(column: 2, row: 3, subIndex: 0),
            GlobalPoint(x: -524 + 512 + 12.8, y: -1440 + 144 + 8)
        )
    }

    // MARK: - Hint targets

    func testHintTargetResolvesToItsCenterAndDrawsOnItsDisplayOnly() throws {
        for arrangement in DisplayArrangement.all {
            let geometry = arrangement.geometry
            let external = try XCTUnwrap(arrangement.externalDisplay)
            let axFrame = GlobalRect(
                x: arrangement.external.minX + 100, y: arrangement.external.minY + 200, width: 80, height: 24
            )

            XCTAssertEqual(
                geometry.clamp(axFrame.center),
                GlobalPoint(x: arrangement.external.minX + 140, y: arrangement.external.minY + 212),
                arrangement.name
            )
            let onExternal = geometry.localRects([axFrame], on: external, margin: HintOverlay.badgeMargin)
            XCTAssertEqual(onExternal.map(\.rect), [CGRect(x: 100, y: 200, width: 80, height: 24)], arrangement.name)
            let primary = try XCTUnwrap(geometry.primary)
            XCTAssertTrue(
                geometry.localRects([axFrame], on: primary, margin: HintOverlay.badgeMargin).isEmpty,
                arrangement.name
            )
        }
    }

    func testTargetStraddlingAnEdgeIsDrawnOnBothDisplays() throws {
        let geometry = DisplayArrangement.all[0].geometry
        let straddling = GlobalRect(x: 1500, y: 100, width: 40, height: 20)

        let primary = try XCTUnwrap(geometry.primary)
        let external = try XCTUnwrap(geometry.display(withID: 2))

        XCTAssertEqual(geometry.localRects([straddling], on: primary).map(\.rect), [
            CGRect(x: 1500, y: 100, width: 40, height: 20),
        ])
        XCTAssertEqual(geometry.localRects([straddling], on: external).map(\.rect), [
            CGRect(x: -12, y: 100, width: 40, height: 20),
        ])
    }

    func testEmptyGeometryNeverCrashes() {
        let geometry = DisplayGeometry.empty
        let point = GlobalPoint(x: 10, y: 10)

        XCTAssertNil(geometry.primary)
        XCTAssertNil(geometry.desktopFrame)
        XCTAssertEqual(geometry.clamp(point), point)
        XCTAssertEqual(geometry.step(from: point, by: CGVector(dx: 5, dy: 0)), GlobalPoint(x: 15, y: 10))
    }

    // MARK: - Private

    private func assertPoint(
        _ actual: GlobalPoint?,
        _ expected: GlobalPoint,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    )
        throws {
        let actual = try XCTUnwrap(actual, message, file: file, line: line)
        XCTAssertEqual(actual.x, expected.x, accuracy: 0.001, message, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 0.001, message, file: file, line: line)
    }
}
