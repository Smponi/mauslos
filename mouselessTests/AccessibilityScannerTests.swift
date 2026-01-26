//
//  AccessibilityScannerTests.swift
//  mouselessTests
//
//  Tests for hint generation and frame validation logic
//

import CoreGraphics
@testable import mouseless
import XCTest

final class AccessibilityScannerTests: XCTestCase {
    // MARK: - Internal

    // MARK: - HintableElement Tests

    func testHintableElementCenterPoint() {
        let frame = CGRect(x: 100, y: 200, width: 50, height: 30)
        let element = createMockElement(frame: frame, hint: "a")

        XCTAssertEqual(element.centerPoint.x, 125, accuracy: 0.01)
        XCTAssertEqual(element.centerPoint.y, 215, accuracy: 0.01)
    }

    func testHintableElementsHaveUniqueIds() {
        let element1 = createMockElement(frame: .zero, hint: "a")
        let element2 = createMockElement(frame: .zero, hint: "a")

        XCTAssertNotEqual(element1.id, element2.id)
    }

    // MARK: - Hint Generation Tests

    // Note: HintMatcher tests are in HintMatcherTests.swift
    // These tests focus on pure generation logic

    // MARK: - Frame Validation Tests

    func testIsValidFrameRejectsZeroSize() {
        // Zero width should be invalid
        let frameZeroWidth = CGRect(x: 100, y: 100, width: 0, height: 50)
        XCTAssertFalse(isValidTestFrame(frameZeroWidth))

        // Zero height should be invalid
        let frameZeroHeight = CGRect(x: 100, y: 100, width: 50, height: 0)
        XCTAssertFalse(isValidTestFrame(frameZeroHeight))
    }

    func testIsValidFrameRejectsNegativeSize() {
        // CGRect with negative dimensions is standardized by CGRect
        // So we test with effectively zero/tiny dimensions
        let negativeFrame = CGRect(x: 100, y: 100, width: 0.5, height: 0.5)
        XCTAssertFalse(isValidTestFrame(negativeFrame))
    }

    func testIsValidFrameAcceptsPositiveSize() {
        let validFrame = CGRect(x: 100, y: 100, width: 50, height: 30)
        XCTAssertTrue(isValidTestFrame(validFrame))
    }

    func testIsValidFrameRejectsTinyFrames() {
        // Too small to be useful
        let tinyFrame = CGRect(x: 100, y: 100, width: 1, height: 1)
        XCTAssertFalse(isValidTestFrame(tinyFrame))
    }

    // MARK: - Hint Generation Algorithm

    func testGenerateHintsSingleChars() {
        let chars = "abc"
        let hints = generateTestHints(count: 3, chars: chars)

        XCTAssertEqual(hints, ["a", "b", "c"])
    }

    func testGenerateHintsTwoCharCombos() {
        let chars = "ab"
        let hints = generateTestHints(count: 5, chars: chars)

        // Should be: a, b, aa, ab, ba
        XCTAssertEqual(hints[0], "a")
        XCTAssertEqual(hints[1], "b")
        XCTAssertEqual(hints[2], "aa")
        XCTAssertEqual(hints[3], "ab")
        XCTAssertEqual(hints[4], "ba")
    }

    func testGenerateHintsLargeCounts() {
        let chars = "asd"
        let hints = generateTestHints(count: 12, chars: chars)

        // 3 single + 9 double = 12
        XCTAssertEqual(hints.count, 12)
        XCTAssertTrue(hints.allSatisfy { !$0.isEmpty })
    }

    // MARK: - Private

    // MARK: - Helpers

    private func createMockElement(frame: CGRect, hint: String) -> HintableElement {
        // Create a dummy AXUIElement for testing.
        // AXElementRef wrapped für korrektes Memory Management.
        let dummyApp = AXUIElementCreateSystemWide()
        return HintableElement(
            elementRef: AXElementRef(dummyApp),
            frame: frame,
            hint: hint,
            description: nil,
            displayText: nil,
            isTextElement: false,
            role: ""
        )
    }

    /// Mirror of isValidFrame logic for testing
    private func isValidTestFrame(_ frame: CGRect) -> Bool {
        guard frame.width > 0 && frame.height > 0 else {
            return false
        }
        // Minimum useful size
        return frame.width > 2 && frame.height > 2
    }

    /// Mirror of generateHints logic for testing
    private func generateTestHints(count: Int, chars: String) -> [String] {
        let baseChars = Array(chars.lowercased())
        var hints: [String] = []

        // Single chars first
        for c in baseChars {
            hints.append(String(c))
            if hints.count >= count {
                return hints
            }
        }

        // Two-char combos
        for c1 in baseChars {
            for c2 in baseChars {
                hints.append("\(c1)\(c2)")
                if hints.count >= count {
                    return hints
                }
            }
        }

        return hints
    }
}
