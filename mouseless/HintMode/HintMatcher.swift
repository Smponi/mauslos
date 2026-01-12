//
//  HintMatcher.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Foundation

class HintMatcher {
    // MARK: - Lifecycle

    init(elements: [HintableElement]) {
        self.elements = elements
    }

    // MARK: - Internal

    enum MatchResult {
        case partial([HintableElement])
        case exactMatch(HintableElement)
        case noMatch
    }

    private(set) var typedChars = ""

    func addChar(_ char: Character) -> MatchResult {
        typedChars.append(char)
        return evaluate()
    }

    func reset() {
        typedChars = ""
    }

    func removeLastChar() {
        if !typedChars.isEmpty {
            typedChars.removeLast()
        }
    }

    // MARK: - Private

    private let elements: [HintableElement]

    private func evaluate() -> MatchResult {
        let matches = elements.filter { $0.hint.hasPrefix(typedChars) }

        if matches.isEmpty {
            return .noMatch
        } else if matches.count == 1 && matches[0].hint == typedChars {
            return .exactMatch(matches[0])
        } else {
            return .partial(matches)
        }
    }
}
