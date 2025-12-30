//
//  HintMatcher.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//


import Foundation

class HintMatcher {
    private let elements: [HintableElement]
    private(set) var typedChars = ""
    
    init(elements: [HintableElement]) {
        self.elements = elements
    }
    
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
    
    enum MatchResult {
        case partial([HintableElement])
        case exactMatch(HintableElement)
        case noMatch
    }
}
