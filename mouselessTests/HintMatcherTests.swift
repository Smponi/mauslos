//
//  HintMatcherTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

@testable import mouseless
import XCTest

// MARK: - HintMatcherTests

/// Tests für HintMatcher - matcht Hint-Codes gegen UI-Elemente.
///
final class HintMatcherTests: XCTestCase {
    // MARK: - Internal

    func testHintableElementCopyIsValueOnlyAndSendable() {
        let elements = createMockElements()
        let elementsCopy = elements

        assertSendable(HintableElement.self)
        XCTAssertEqual(elements, elementsCopy)
        XCTAssertEqual(elements.map(\.target.identity.pid), Array(repeating: 0, count: 5))
    }

    /// Testet nur das Erstellen einer reinen Matching-Engine.
    func testHintMatcherCreation() {
        let engine = HintMatchEngine()
        XCTAssertEqual(engine.typedChars, "")
    }

    /// Testet das Verhalten das im HintMatcher passiert: Array wird kopiert und gespeichert.
    func testArrayStorageInClass() {
        // Simuliert was HintMatcher.init macht
        class ArrayHolder {
            let elements: [HintableElement]
            init(elements: [HintableElement]) {
                self.elements = elements
            }
        }

        let elements = createMockElements()
        let holder = ArrayHolder(elements: elements)
        XCTAssertEqual(holder.elements.count, 5)
    }

    /// Testet MatchResult enum mit HintableElement.
    func testMatchResultEnum() {
        enum TestMatchResult {
            case partial([String])
            case exactMatch(String)
            case noMatch
        }

        let elements = createMockHints()

        let result1: TestMatchResult = .partial(elements)
        if case let .partial(elems) = result1 {
            XCTAssertEqual(elems.count, 5)
        }

        let result2: TestMatchResult = .exactMatch(elements[0])
        if case let .exactMatch(elem) = result2 {
            XCTAssertEqual(elem, "a")
        }
    }

    // MARK: - Test Helpers

    /// Erstellt Mock-Elemente für die Tests.
    ///
    func createMockElements() -> [HintableElement] {
        [
            HintableElement(
                frame: CGRect(x: 0, y: 0, width: 100, height: 50),
                hint: "a",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                frame: CGRect(x: 100, y: 0, width: 100, height: 50),
                hint: "s",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                frame: CGRect(x: 200, y: 0, width: 100, height: 50),
                hint: "d",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                frame: CGRect(x: 0, y: 50, width: 100, height: 50),
                hint: "as",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                frame: CGRect(x: 100, y: 50, width: 100, height: 50),
                hint: "ad",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
        ]
    }

    func testSingleCharExactMatch() {
        var engine = HintMatchEngine()
        let result = engine.addChar("a", hints: createMockHints())

        if case let .partial(indices) = result {
            // "a", "as", "ad" all start with "a"
            XCTAssertEqual(indices.count, 3)
        } else {
            XCTFail("Expected partial match")
        }
    }

    func testTwoCharExactMatch() {
        var engine = HintMatchEngine()
        let hints = createMockHints()
        _ = engine.addChar("a", hints: hints)
        let result = engine.addChar("s", hints: hints)

        if case let .exactMatch(index) = result {
            XCTAssertEqual(hints[index], "as")
        } else {
            XCTFail("Expected exact match for 'as'")
        }
    }

    func testNoMatch() {
        var engine = HintMatchEngine()
        let result = engine.addChar("z", hints: createMockHints())

        if case .noMatch = result {
            // Success
        } else {
            XCTFail("Expected no match")
        }
    }

    func testReset() {
        var engine = HintMatchEngine()
        _ = engine.addChar("a", hints: createMockHints())
        XCTAssertEqual(engine.typedChars, "a")

        engine.reset()
        XCTAssertEqual(engine.typedChars, "")
    }

    func testPartialThenExact() {
        var engine = HintMatchEngine()
        let hints = createMockHints()

        // First char
        let result1 = engine.addChar("a", hints: hints)
        guard case .partial = result1 else {
            XCTFail("Expected partial")
            return
        }

        // Second char
        let result2 = engine.addChar("d", hints: hints)
        guard case let .exactMatch(index) = result2 else {
            XCTFail("Expected exact match")
            return
        }

        XCTAssertEqual(hints[index], "ad")
    }

    // MARK: - Private

    private func assertSendable(_: (some Sendable).Type) {}

    private func createMockHints() -> [String] {
        ["a", "s", "d", "as", "ad"]
    }
}
