//
//  HintMatcherTests.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

@testable import mouseless
import XCTest

/// Tests für HintMatcher - matcht Hint-Codes gegen UI-Elemente.
///
/// **Memory Management Fix:**
/// Diese Tests haben früher gecrasht wegen AXUIElement Double-Free.
/// Das wurde mit AXElementRef gefixt - siehe `AXElementRef.swift`.
final class HintMatcherTests: XCTestCase {
    // MARK: - Memory Management Tests

    /// Testet dass AXElementRef korrekt retained/released ohne Crash.
    func testAXElementRefMemoryManagement() {
        // Erstelle mehrere AXElementRef-Instanzen
        var refs: [AXElementRef] = []
        for _ in 0..<10 {
            refs.append(AXElementRef(AXUIElementCreateSystemWide()))
        }

        // Kopiere das Array (sollte nur Klassen-Pointer kopieren, nicht AXUIElement)
        let refsCopy = refs

        // Lösche das Original
        refs.removeAll()

        // Die Kopie sollte noch gültig sein
        XCTAssertEqual(refsCopy.count, 10)

        // Zugriff auf element sollte funktionieren
        for ref in refsCopy {
            _ = ref.element  // Sollte nicht crashen
        }
    }

    /// Testet HintableElement Kopieren ohne Crash.
    func testHintableElementCopy() {
        let elements = createMockElements()

        // Kopiere Array
        let elementsCopy = elements

        // Original und Kopie sollten beide funktionieren
        XCTAssertEqual(elements.count, elementsCopy.count)

        // Zugriff auf element sollte funktionieren
        for element in elementsCopy {
            _ = element.element  // Sollte nicht crashen
        }
    }

    /// Testet nur das Erstellen eines HintMatcher.
    func testHintMatcherCreation() {
        // Schritt 1: Elemente erstellen (das funktioniert laut testHintableElementCopy)
        let elements = createMockElements()
        print("Elements created: \(elements.count)")

        // Schritt 2: HintMatcher erstellen
        print("Creating HintMatcher...")
        let matcher = HintMatcher(elements: elements)
        print("HintMatcher created")

        // Schritt 3: Zugriff auf typedChars
        print("Accessing typedChars...")
        XCTAssertEqual(matcher.typedChars, "")
        print("Test completed")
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
            case partial([HintableElement])
            case exactMatch(HintableElement)
            case noMatch
        }

        let elements = createMockElements()

        let result1: TestMatchResult = .partial(elements)
        if case let .partial(elems) = result1 {
            XCTAssertEqual(elems.count, 5)
        }

        let result2: TestMatchResult = .exactMatch(elements[0])
        if case let .exactMatch(elem) = result2 {
            XCTAssertEqual(elem.hint, "a")
        }
    }

    // MARK: - Test Helpers

    /// Erstellt Mock-Elemente für die Tests.
    ///
    /// Jedes HintableElement braucht seinen eigenen AXUIElement.
    /// Der AXElementRef-Wrapper kümmert sich um korrektes Memory Management:
    /// - Beim Erstellen: CFRetain (Reference Count +1)
    /// - Beim Zerstören: CFRelease (Reference Count -1)
    func createMockElements() -> [HintableElement] {
        return [
            HintableElement(
                elementRef: AXElementRef(AXUIElementCreateSystemWide()),
                frame: CGRect(x: 0, y: 0, width: 100, height: 50),
                hint: "a",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                elementRef: AXElementRef(AXUIElementCreateSystemWide()),
                frame: CGRect(x: 100, y: 0, width: 100, height: 50),
                hint: "s",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                elementRef: AXElementRef(AXUIElementCreateSystemWide()),
                frame: CGRect(x: 200, y: 0, width: 100, height: 50),
                hint: "d",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                elementRef: AXElementRef(AXUIElementCreateSystemWide()),
                frame: CGRect(x: 0, y: 50, width: 100, height: 50),
                hint: "as",
                description: nil,
                displayText: nil,
                isTextElement: false,
                role: ""
            ),
            HintableElement(
                elementRef: AXElementRef(AXUIElementCreateSystemWide()),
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
