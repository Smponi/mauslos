//
//  HintMatcher.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Foundation

// MARK: - HintMatchEngine

struct HintMatchEngine {
    enum Evaluation {
        case partial([Int])
        case exactMatch(Int)
        case noMatch
    }

    private(set) var typedChars = ""

    mutating func addChar(_ char: Character, hints: [String]) -> Evaluation {
        typedChars.append(char)
        return evaluate(hints: hints)
    }

    mutating func reset() {
        typedChars = ""
    }

    mutating func removeLastChar() {
        if !typedChars.isEmpty {
            typedChars.removeLast()
        }
    }

    func evaluate(hints: [String]) -> Evaluation {
        let matches = hints.enumerated().filter { _, hint in
            hint.hasPrefix(typedChars)
        }

        if matches.isEmpty {
            return .noMatch
        } else if matches.count == 1, matches[0].element == typedChars {
            return .exactMatch(matches[0].offset)
        } else {
            return .partial(matches.map(\.offset))
        }
    }
}

// MARK: - HintMatcher

final class HintMatcher {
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
        let result = engine.addChar(char, hints: hints)
        typedChars = engine.typedChars
        return map(result)
    }

    func reset() {
        engine.reset()
        typedChars = engine.typedChars
    }

    func removeLastChar() {
        engine.removeLastChar()
        typedChars = engine.typedChars
    }

    // MARK: - Private

    private let elements: [HintableElement]
    private lazy var hints = elements.map(\.hint)
    private var engine = HintMatchEngine()

    private func map(_ result: HintMatchEngine.Evaluation) -> MatchResult {
        switch result {
        case let .partial(indices):
            .partial(indices.map { elements[$0] })
        case let .exactMatch(index):
            .exactMatch(elements[index])
        case .noMatch:
            .noMatch
        }
    }
}
