//
//  MockDependencies.swift
//  mouselessTests
//
//  Test mocks and protocols for DI testing
//

import Foundation
import CoreGraphics
@testable import mouseless

// MARK: - Protocols (will move to main target in Phase 3)

protocol MouseControlling: AnyObject {
    var currentPosition: CGPoint { get }
    func moveTo(_ point: CGPoint)
    func move(vector: CGVector, speedMultiplier: CGFloat)
    func click()
    func rightClick()
    func doubleClick()
    func toggleDrag()
    func scroll(vector: CGVector)
}

protocol SettingsProviding: AnyObject {
    var cursorSpeed: Double { get }
    var selectedModifier: ModifierKey { get }
    var hintCharacters: String { get }
    var hintScanningDepth: Int { get }
    var gridRightClickModifier: ModifierKey { get }
    var keyMapping: [UInt16: MouseAction] { get }
    func action(for keyCode: UInt16) -> MouseAction?
}

protocol HintModeControlling: AnyObject {
    var delegate: HintModeDelegate? { get set }
    var isActive: Bool { get }
    func activate()
    func deactivate()
    func handleChar(_ char: Character) -> Bool
    func handleBackspace() -> Bool
}

protocol GridModeControlling: AnyObject {
    var delegate: GridModeDelegate? { get set }
    var isActive: Bool { get }
    var allowsMovement: Bool { get }
    func activate()
    func deactivate()
    func handleKeyCode(_ keyCode: UInt16, modifiers: CGEventFlags) -> Bool
    func handleBackspace() -> Bool
}

// MARK: - Mock Implementations

final class MockMouseController: MouseControlling {
    var currentPosition: CGPoint = CGPoint(x: 500, y: 500)

    // Call tracking
    var moveToCallCount = 0
    var moveToCalledWith: [CGPoint] = []

    var moveCallCount = 0
    var moveCalledWith: [(vector: CGVector, speed: CGFloat)] = []

    var clickCallCount = 0
    var rightClickCallCount = 0
    var doubleClickCallCount = 0
    var toggleDragCallCount = 0
    var scrollCallCount = 0
    var scrollCalledWith: [CGVector] = []

    func moveTo(_ point: CGPoint) {
        moveToCallCount += 1
        moveToCalledWith.append(point)
        currentPosition = point
    }

    func move(vector: CGVector, speedMultiplier: CGFloat = 1.0) {
        moveCallCount += 1
        moveCalledWith.append((vector, speedMultiplier))
        currentPosition = CGPoint(
            x: currentPosition.x + vector.dx * speedMultiplier,
            y: currentPosition.y + vector.dy * speedMultiplier
        )
    }

    func click() {
        clickCallCount += 1
    }

    func rightClick() {
        rightClickCallCount += 1
    }

    func doubleClick() {
        doubleClickCallCount += 1
    }

    func toggleDrag() {
        toggleDragCallCount += 1
    }

    func scroll(vector: CGVector) {
        scrollCallCount += 1
        scrollCalledWith.append(vector)
    }

    func reset() {
        currentPosition = CGPoint(x: 500, y: 500)
        moveToCallCount = 0
        moveToCalledWith = []
        moveCallCount = 0
        moveCalledWith = []
        clickCallCount = 0
        rightClickCallCount = 0
        doubleClickCallCount = 0
        toggleDragCallCount = 0
        scrollCallCount = 0
        scrollCalledWith = []
    }
}

final class MockSettings: SettingsProviding {
    var cursorSpeed: Double = 20.0
    var selectedModifier: ModifierKey = .option
    var hintCharacters: String = "asdfghjkl"
    var hintScanningDepth: Int = 15
    var gridRightClickModifier: ModifierKey = .shift
    var keyMapping: [UInt16: MouseAction] = [
        0x10: .moveLeft,   // Y
        0x20: .moveDown,   // U
        0x22: .moveUp,     // I
        0x1F: .moveRight,  // O
        0x31: .click,      // Space
        0x0E: .rightClick, // E
        0x03: .hintMode,   // F
        0x05: .gridMode    // G
    ]

    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }
}

final class MockHintController: HintModeControlling {
    weak var delegate: HintModeDelegate?
    private(set) var isActive: Bool = false

    var activateCallCount = 0
    var deactivateCallCount = 0
    var handleCharCallCount = 0
    var handleCharCalledWith: [Character] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleCharReturnValue = true
    var handleBackspaceReturnValue = true

    func activate() {
        activateCallCount += 1
        isActive = true
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
    }

    func handleChar(_ char: Character) -> Bool {
        handleCharCallCount += 1
        handleCharCalledWith.append(char)
        return handleCharReturnValue
    }

    func handleBackspace() -> Bool {
        handleBackspaceCallCount += 1
        return handleBackspaceReturnValue
    }

    func reset() {
        isActive = false
        activateCallCount = 0
        deactivateCallCount = 0
        handleCharCallCount = 0
        handleCharCalledWith = []
        handleBackspaceCallCount = 0
    }
}

final class MockGridController: GridModeControlling {
    weak var delegate: GridModeDelegate?
    private(set) var isActive: Bool = false
    var allowsMovement: Bool = false

    var activateCallCount = 0
    var deactivateCallCount = 0
    var handleKeyCodeCallCount = 0
    var handleKeyCodeCalledWith: [(keyCode: UInt16, modifiers: CGEventFlags)] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleKeyCodeReturnValue = true
    var handleBackspaceReturnValue = true

    func activate() {
        activateCallCount += 1
        isActive = true
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
    }

    func handleKeyCode(_ keyCode: UInt16, modifiers: CGEventFlags) -> Bool {
        handleKeyCodeCallCount += 1
        handleKeyCodeCalledWith.append((keyCode, modifiers))
        return handleKeyCodeReturnValue
    }

    func handleBackspace() -> Bool {
        handleBackspaceCallCount += 1
        return handleBackspaceReturnValue
    }

    func reset() {
        isActive = false
        allowsMovement = false
        activateCallCount = 0
        deactivateCallCount = 0
        handleKeyCodeCallCount = 0
        handleKeyCodeCalledWith = []
        handleBackspaceCallCount = 0
    }
}
