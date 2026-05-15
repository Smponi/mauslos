//
//  MockDependencies.swift
//  mouselessTests
//
//  Test mocks and protocols for DI testing
//

import CoreGraphics
import Foundation
@testable import mouseless

// MARK: - MouseControlling

protocol MouseControlling: AnyObject {
    var currentPosition: CGPoint { get }
    func moveTo(_ point: CGPoint)
    func move(vector: CGVector, speedMultiplier: CGFloat)
    func click(modifiers: CGEventFlags)
    func rightClick(modifiers: CGEventFlags)
    func doubleClick(modifiers: CGEventFlags)
    func toggleDrag(modifiers: CGEventFlags)
    func scroll(vector: CGVector)
    func scrollAt(vector: CGVector, location: CGPoint)
    func scrollBurstAt(dy: Int32, location: CGPoint)
    func performClick(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)
    func stopScrolling()
    func invalidatePositionCache()
}

// MARK: - SettingsProviding

protocol SettingsProviding: AnyObject {
    var cursorSpeed: Double { get }
    var activationModifiers: ActivationModifierSet { get }
    var activationModifierFlags: CGEventFlags { get }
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
    var scrollModeEnabled: Bool { get }
    func action(for keyCode: UInt16) -> MouseAction?
}

// MARK: - HintModeControlling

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

// MARK: - GridModeControlling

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

// MARK: - MockMouseController

final class MockMouseController: MouseControlling {
    var currentPosition = CGPoint(x: 500, y: 500)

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

    var scrollAtCallCount = 0
    var scrollAtCalledWith: [(vector: CGVector, location: CGPoint)] = []

    var scrollBurstAtCallCount = 0
    var scrollBurstAtCalledWith: [(dy: Int32, location: CGPoint)] = []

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

    func toggleDrag(modifiers _: CGEventFlags) {
        toggleDragCallCount += 1
    }

    func scroll(vector: CGVector) {
        scrollCallCount += 1
        scrollCalledWith.append(vector)
    }

    func scrollAt(vector: CGVector, location: CGPoint) {
        scrollAtCallCount += 1
        scrollAtCalledWith.append((vector, location))
    }

    func scrollBurstAt(dy: Int32, location: CGPoint) {
        scrollBurstAtCallCount += 1
        scrollBurstAtCalledWith.append((dy, location))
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
        scrollBurstAtCallCount = 0
        scrollBurstAtCalledWith = []
    }
}

// MARK: - MockSettings

final class MockSettings: SettingsProviding {
    var cursorSpeed = 20.0
    var activationModifiers: ActivationModifierSet = .default
    var hintCharacters = "asdfghjkl"
    var hintScanningDepth = 15
    var gridRightClickModifier: ModifierKey = .shift
    var loggingEnabled = false
    var loggingLevel = 0
    var modeClickConfig: ModeClickConfig = .default
    var scrollSpeed = 5.0
    var scrollAcceleration = true
    var scrollAccelerationMax = 3.0
    var keyMapping: [UInt16: MouseAction] = [
        0x10: .moveLeft, // Y
        0x20: .moveDown, // U
        0x22: .moveUp, // I
        0x1F: .moveRight, // O
        0x31: .click, // Space
        0x0E: .rightClick, // E
        0x03: .hintMode, // F
        0x05: .gridMode, // G
    ]

    /// VIM Mode
    var vimModeConfig: VIMModeConfig = .default
    /// Drag Mode
    var dragModeModifierFlags: CGEventFlags = []

    /// Action Mode
    var actionModeIncludeSystemMenu = false
    var actionModeShowHintLabels = true
    var actionModeIncludeMenuBar = true

    /// Hint Label Size
    var hintLabelScale = 0.85

    /// Mode Enable/Disable
    var hintModeEnabled = true
    var gridModeEnabled = true
    var actionModeEnabled = true
    var scrollModeEnabled = true

    /// Electron/Chromium Support
    var electronAccessibilityEnabled = true

    /// Experimental Heuristics
    var experimentalHeuristicsEnabled = false

    /// Animations
    var animationsEnabled = true

    var vimModeEnabled: Bool {
        vimModeConfig.enabled
    }

    var activationModifierFlags: CGEventFlags {
        activationModifiers.cgEventFlags
    }

    func action(for keyCode: UInt16) -> MouseAction? {
        keyMapping[keyCode]
    }
}

// MARK: - MockHintController

final class MockHintController: HintModeControlling {
    weak var delegate: HintModeDelegate?
    private(set) var isActive = false
    private(set) var isDragMode = false

    var activateCallCount = 0
    var activateCalledWithDragMode: [Bool] = []
    var deactivateCallCount = 0
    var handleCharCallCount = 0
    var handleCharCalledWith: [Character] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleCharReturnValue = true
    var handleBackspaceReturnValue = true

    var handleActionKeyCallCount = 0
    var handleActionKeyReturnValue = false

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

// MARK: - MockGridController

final class MockGridController: GridModeControlling {
    weak var delegate: GridModeDelegate?
    private(set) var isActive = false
    private(set) var isDragMode = false
    var allowsMovement = false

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

// MARK: - MockVIMModeController

final class MockVIMModeController: VIMModeControlling {
    weak var delegate: VIMModeDelegate?
    private(set) var state: VIMState = .insert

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

    var isActive: Bool {
        state.isNormalOrPending
    }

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

    func shouldAutoInsert(bundleID _: String) -> Bool {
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
