//
//  HintMatcherTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

@testable import mouseless
import XCTest

final class HintMatcherTests: XCTestCase {
    func createMockElements() -> [HintableElement] {
        // Wir brauchen AXUIElement nicht für Matcher-Tests
        let dummyElement = AXUIElementCreateSystemWide()

        return [
            HintableElement(
                element: dummyElement,
                frame: CGRect(x: 0, y: 0, width: 100, height: 50),
                hint: "a",
                description: nil
            ),
            HintableElement(
                element: dummyElement,
                frame: CGRect(x: 100, y: 0, width: 100, height: 50),
                hint: "s",
                description: nil
            ),
            HintableElement(
                element: dummyElement,
                frame: CGRect(x: 200, y: 0, width: 100, height: 50),
                hint: "d",
                description: nil
            ),
            HintableElement(
                element: dummyElement,
                frame: CGRect(x: 0, y: 50, width: 100, height: 50),
                hint: "as",
                description: nil
            ),
            HintableElement(
                element: dummyElement,
                frame: CGRect(x: 100, y: 50, width: 100, height: 50),
                hint: "ad",
                description: nil
            ),
        ]
    }

    func testSingleCharExactMatch() {
        let matcher = HintMatcher(elements: createMockElements())
        let result = matcher.addChar("a")

        if case let .partial(elements) = result {
            // "a", "as", "ad" all start with "a"
            XCTAssertEqual(elements.count, 3)
        } else {
            XCTFail("Expected partial match")
        }
    }

    func testTwoCharExactMatch() {
        let matcher = HintMatcher(elements: createMockElements())
        _ = matcher.addChar("a")
        let result = matcher.addChar("s")

        if case let .exactMatch(element) = result {
            XCTAssertEqual(element.hint, "as")
        } else {
            XCTFail("Expected exact match for 'as'")
        }
    }

    func testNoMatch() {
        let matcher = HintMatcher(elements: createMockElements())
        let result = matcher.addChar("z")

        if case .noMatch = result {
            // Success
        } else {
            XCTFail("Expected no match")
        }
    }

    func testReset() {
        let matcher = HintMatcher(elements: createMockElements())
        _ = matcher.addChar("a")
        XCTAssertEqual(matcher.typedChars, "a")

        matcher.reset()
        XCTAssertEqual(matcher.typedChars, "")
    }

    func testPartialThenExact() {
        let matcher = HintMatcher(elements: createMockElements())

        // First char
        let result1 = matcher.addChar("a")
        guard case .partial = result1 else {
            XCTFail("Expected partial")
            return
        }

        // Second char
        let result2 = matcher.addChar("d")
        guard case let .exactMatch(element) = result2 else {
            XCTFail("Expected exact match")
            return
        }

        XCTAssertEqual(element.hint, "ad")
    }
}
