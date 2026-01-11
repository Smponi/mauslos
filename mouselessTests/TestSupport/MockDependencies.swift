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
    func click(modifiers: CGEventFlags)
    func rightClick(modifiers: CGEventFlags)
    func doubleClick(modifiers: CGEventFlags)
    func toggleDrag(modifiers: CGEventFlags)
    func scroll(vector: CGVector)
    func performClick(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)
    func stopScrolling()
}

protocol SettingsProviding: AnyObject {
    var cursorSpeed: Double { get }
    var selectedModifier: ModifierKey { get }
    var hintCharacters: String { get }
    var hintScanningDepth: Int { get }
    var gridRightClickModifier: ModifierKey { get }
    var keyMapping: [UInt16: MouseAction] { get }
    var loggingEnabled: Bool { get }
    var loggingLevel: Int { get }
    var modeClickConfig: ModeClickConfig { get }
    var scrollSpeed: Double { get }
    var scrollAcceleration: Bool { get }
    var scrollAccelerationMax: Double { get }
    var vimModeConfig: VIMModeConfig { get }
    var vimModeEnabled: Bool { get }
    func action(for keyCode: UInt16) -> MouseAction?
}

protocol HintModeControlling: AnyObject {
    var delegate: HintModeDelegate? { get set }
    var isActive: Bool { get }
    var isDragMode: Bool { get }
    func activate(inDragMode: Bool)
    func deactivate()
    func handleChar(_ char: Character) -> Bool
    func handleBackspace() -> Bool
    func handleActionKey() -> Bool
}

protocol GridModeControlling: AnyObject {
    var delegate: GridModeDelegate? { get set }
    var isActive: Bool { get }
    var allowsMovement: Bool { get }
    var isDragMode: Bool { get }
    func activate(inDragMode: Bool)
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
    var clickCalledWithModifiers: [CGEventFlags] = []
    var rightClickCallCount = 0
    var rightClickCalledWithModifiers: [CGEventFlags] = []
    var doubleClickCallCount = 0
    var doubleClickCalledWithModifiers: [CGEventFlags] = []
    var toggleDragCallCount = 0
    var scrollCallCount = 0
    var scrollCalledWith: [CGVector] = []
    var performClickCallCount = 0
    var performClickCalledWith: [(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)] = []
    var stopScrollingCallCount = 0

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

    func click(modifiers: CGEventFlags) {
        clickCallCount += 1
        clickCalledWithModifiers.append(modifiers)
    }

    func rightClick(modifiers: CGEventFlags) {
        rightClickCallCount += 1
        rightClickCalledWithModifiers.append(modifiers)
    }

    func doubleClick(modifiers: CGEventFlags) {
        doubleClickCallCount += 1
        doubleClickCalledWithModifiers.append(modifiers)
    }

    func toggleDrag(modifiers: CGEventFlags) {
        toggleDragCallCount += 1
    }

    func scroll(vector: CGVector) {
        scrollCallCount += 1
        scrollCalledWith.append(vector)
    }

    func performClick(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags) {
        performClickCallCount += 1
        performClickCalledWith.append((button, clickType, modifiers))
    }

    func stopScrolling() {
        stopScrollingCallCount += 1
    }

    func invalidatePositionCache() {
        // No-op for mock
    }

    func reset() {
        currentPosition = CGPoint(x: 500, y: 500)
        moveToCallCount = 0
        moveToCalledWith = []
        moveCallCount = 0
        moveCalledWith = []
        clickCallCount = 0
        clickCalledWithModifiers = []
        rightClickCallCount = 0
        rightClickCalledWithModifiers = []
        doubleClickCallCount = 0
        doubleClickCalledWithModifiers = []
        toggleDragCallCount = 0
        scrollCallCount = 0
        scrollCalledWith = []
        performClickCallCount = 0
        performClickCalledWith = []
        stopScrollingCallCount = 0
    }
}

final class MockSettings: SettingsProviding {
    var cursorSpeed: Double = 20.0
    var selectedModifier: ModifierKey = .option
    var hintCharacters: String = "asdfghjkl"
    var hintScanningDepth: Int = 15
    var gridRightClickModifier: ModifierKey = .shift
    var loggingEnabled: Bool = false
    var loggingLevel: Int = 0
    var modeClickConfig: ModeClickConfig = .default
    var scrollSpeed: Double = 5.0
    var scrollAcceleration: Bool = true
    var scrollAccelerationMax: Double = 3.0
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

    // VIM Mode
    var vimModeConfig: VIMModeConfig = .default
    var vimModeEnabled: Bool { vimModeConfig.enabled }

    // Drag Mode
    var dragModeModifierFlags: CGEventFlags = []

    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }
}

final class MockHintController: HintModeControlling {
    weak var delegate: HintModeDelegate?
    private(set) var isActive: Bool = false
    private(set) var isDragMode: Bool = false

    var activateCallCount = 0
    var activateCalledWithDragMode: [Bool] = []
    var deactivateCallCount = 0
    var handleCharCallCount = 0
    var handleCharCalledWith: [Character] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleCharReturnValue = true
    var handleBackspaceReturnValue = true

    func activate(inDragMode: Bool = false) {
        activateCallCount += 1
        activateCalledWithDragMode.append(inDragMode)
        isActive = true
        isDragMode = inDragMode
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
        isDragMode = false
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

    var handleActionKeyCallCount = 0
    var handleActionKeyReturnValue = false

    func handleActionKey() -> Bool {
        handleActionKeyCallCount += 1
        return handleActionKeyReturnValue
    }

    func reset() {
        isActive = false
        isDragMode = false
        activateCallCount = 0
        activateCalledWithDragMode = []
        deactivateCallCount = 0
        handleCharCallCount = 0
        handleCharCalledWith = []
        handleBackspaceCallCount = 0
        handleActionKeyCallCount = 0
    }
}

final class MockGridController: GridModeControlling {
    weak var delegate: GridModeDelegate?
    private(set) var isActive: Bool = false
    private(set) var isDragMode: Bool = false
    var allowsMovement: Bool = false

    var activateCallCount = 0
    var activateCalledWithDragMode: [Bool] = []
    var deactivateCallCount = 0
    var handleKeyCodeCallCount = 0
    var handleKeyCodeCalledWith: [(keyCode: UInt16, modifiers: CGEventFlags)] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleKeyCodeReturnValue = true
    var handleBackspaceReturnValue = true

    func activate(inDragMode: Bool = false) {
        activateCallCount += 1
        activateCalledWithDragMode.append(inDragMode)
        isActive = true
        isDragMode = inDragMode
    }

    func deactivate() {
        deactivateCallCount += 1
        isActive = false
        isDragMode = false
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
        isDragMode = false
        allowsMovement = false
        activateCallCount = 0
        activateCalledWithDragMode = []
        deactivateCallCount = 0
        handleKeyCodeCallCount = 0
        handleKeyCodeCalledWith = []
        handleBackspaceCallCount = 0
    }
}

// MARK: - Mock VIM Mode Controller

final class MockVIMModeController: VIMModeControlling {
    weak var delegate: VIMModeDelegate?
    private(set) var state: VIMState = .insert

    var isActive: Bool { state.isNormalOrPending }

    var activateCallCount = 0
    var deactivateCallCount = 0
    var enterNormalCallCount = 0
    var enterInsertCallCount = 0
    var handleKeyEventCallCount = 0
    var handleKeyEventCalledWith: [(keyCode: UInt16, flags: CGEventFlags, isKeyDown: Bool)] = []
    var appDidActivateCallCount = 0
    var appDidActivateCalledWith: [String] = []

    // Configurable return values
    var handleKeyEventReturnValue: VIMEventResult = .passThrough
    var shouldAutoInsertReturnValue = false
    var checkSecureFieldFocusReturnValue = false

    func activate() {
        activateCallCount += 1
    }

    func deactivate() {
        deactivateCallCount += 1
    }

    func enterNormal() {
        enterNormalCallCount += 1
        state = .normal
        delegate?.vimModeDidChangeState(.normal)
    }

    func enterInsert() {
        enterInsertCallCount += 1
        state = .insert
        delegate?.vimModeDidChangeState(.insert)
    }

    func handleKeyEvent(keyCode: UInt16, flags: CGEventFlags, isKeyDown: Bool) -> VIMEventResult {
        handleKeyEventCallCount += 1
        handleKeyEventCalledWith.append((keyCode, flags, isKeyDown))
        return handleKeyEventReturnValue
    }

    func shouldAutoInsert(bundleID: String) -> Bool {
        shouldAutoInsertReturnValue
    }

    func appDidActivate(bundleID: String) {
        appDidActivateCallCount += 1
        appDidActivateCalledWith.append(bundleID)
    }

    func checkSecureFieldFocus() -> Bool {
        checkSecureFieldFocusReturnValue
    }

    func reset() {
        state = .insert
        activateCallCount = 0
        deactivateCallCount = 0
        enterNormalCallCount = 0
        enterInsertCallCount = 0
        handleKeyEventCallCount = 0
        handleKeyEventCalledWith = []
        appDidActivateCallCount = 0
        appDidActivateCalledWith = []
    }
}
