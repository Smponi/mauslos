import CoreGraphics
@testable import mouseless
import XCTest

final class ScreenGeometryTests: XCTestCase {
    func testDesktopFrameSpansAllScreens() {
        let primaryWidth: CGFloat = 144 * 10
        let secondaryX: CGFloat = 144 * 10
        let secondaryWidth: CGFloat = 192 * 10
        let secondaryHeight: CGFloat = 108 * 10
        let leftScreenX: CGFloat = -120 * 10
        let leftScreenWidth: CGFloat = 120 * 10
        let leftScreenHeight: CGFloat = 192 * 10

        let primary = CGRect(x: 0, y: 0, width: primaryWidth, height: 900)
        let secondary = CGRect(x: secondaryX, y: -200, width: secondaryWidth, height: secondaryHeight)
        let left = CGRect(x: leftScreenX, y: 100, width: leftScreenWidth, height: leftScreenHeight)
        let frames = [primary, secondary, left]

        XCTAssertEqual(
            ScreenGeometry.desktopFrame(for: frames),
            CGRect(x: leftScreenX, y: -200, width: 456 * 10, height: 222 * 10)
        )
    }

    func testClampKeepsPointOnContainingScreen() {
        let primaryWidth: CGFloat = 144 * 10
        let secondaryX: CGFloat = 144 * 10
        let secondaryWidth: CGFloat = 192 * 10
        let secondaryHeight: CGFloat = 108 * 10

        let primary = CGRect(x: 0, y: 0, width: primaryWidth, height: 900)
        let secondary = CGRect(x: secondaryX, y: 0, width: secondaryWidth, height: secondaryHeight)
        let frames = [primary, secondary]

        let point = CGPoint(x: 160 * 10, y: 400)

        XCTAssertEqual(ScreenGeometry.clamp(point, to: frames), point)
    }

    func testClampChoosesNearestDisplay() {
        let primaryWidth: CGFloat = 144 * 10
        let secondaryX: CGFloat = 180 * 10
        let secondaryWidth: CGFloat = 192 * 10
        let secondaryHeight: CGFloat = 108 * 10

        let primary = CGRect(x: 0, y: 0, width: primaryWidth, height: 900)
        let secondary = CGRect(x: secondaryX, y: 0, width: secondaryWidth, height: secondaryHeight)
        let frames = [primary, secondary]

        XCTAssertEqual(
            ScreenGeometry.clamp(CGPoint(x: 170 * 10, y: 500), to: frames),
            CGPoint(x: secondaryX, y: 500)
        )
    }

    func testLocalRectOffsetsByContainerOrigin() {
        let container = CGRect(x: -120 * 10, y: -200, width: 456 * 10, height: 222 * 10)
        let rect = CGRect(x: 150 * 10, y: 120, width: 240, height: 80)

        XCTAssertEqual(
            ScreenGeometry.localRect(rect, in: container),
            CGRect(x: 270 * 10, y: 320, width: 240, height: 80)
        )
    }

    func testAccessibilityDesktopFrameUsesTopLeftPrimaryOrigin() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let displayAbove = CGRect(x: 0, y: 900, width: 1920, height: 1080)
        let displayBelow = CGRect(x: -200, y: -1080, width: 1600, height: 1080)

        XCTAssertEqual(
            ScreenGeometry.accessibilityDesktopFrame(
                for: [primary, displayAbove, displayBelow],
                primaryFrame: primary
            ),
            CGRect(x: -200, y: -1080, width: 2120, height: 3060)
        )
    }

    func testAccessibilityFrameFlipsVerticalScreenArrangement() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let displayBelow = CGRect(x: 0, y: -1080, width: 1600, height: 1080)

        XCTAssertEqual(
            ScreenGeometry.accessibilityFrame(for: displayBelow, primaryFrame: primary),
            CGRect(x: 0, y: 900, width: 1600, height: 1080)
        )
    }
}
