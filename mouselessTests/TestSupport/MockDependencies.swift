//
//  MockDependencies.swift
//  mouselessTests
//
//  Test mocks and protocols for DI testing
//

import CoreGraphics
import Foundation
@testable import mouseless

// MARK: - MockMouseController

final class MockMouseController: MouseControlling {
    var currentPosition = GlobalPoint(x: 500, y: 500)

    // Call tracking
    var moveToCallCount = 0
    var moveToCalledWith: [GlobalPoint] = []

    var moveCallCount = 0
    var moveCalledWith: [(vector: CGVector, speed: CGFloat)] = []

    var clickCallCount = 0
    var clickCalledWithModifiers: [CGEventFlags] = []
    var rightClickCallCount = 0
    var rightClickCalledWithModifiers: [CGEventFlags] = []
    var doubleClickCallCount = 0
    var doubleClickCalledWithModifiers: [CGEventFlags] = []
    var scrollCallCount = 0
    var scrollCalledWith: [CGVector] = []
    var performClickCallCount = 0
    var performClickCalledWith: [(button: MouseButton, clickType: ClickType, modifiers: CGEventFlags)] = []
    var stopScrollingCallCount = 0

    var scrollAtCallCount = 0
    var scrollAtCalledWith: [(vector: CGVector, location: GlobalPoint)] = []

    var scrollBurstAtCallCount = 0
    var scrollBurstAtCalledWith: [(dy: Int32, location: GlobalPoint)] = []

    func moveTo(_ point: GlobalPoint) {
        moveToCallCount += 1
        moveToCalledWith.append(point)
        currentPosition = point
    }

    func move(vector: CGVector, speedMultiplier: CGFloat = 1.0) {
        moveCallCount += 1
        moveCalledWith.append((vector, speedMultiplier))
        currentPosition = GlobalPoint(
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

    func scroll(vector: CGVector) {
        scrollCallCount += 1
        scrollCalledWith.append(vector)
    }

    func scrollAt(vector: CGVector, location: GlobalPoint) {
        scrollAtCallCount += 1
        scrollAtCalledWith.append((vector, location))
    }

    func scrollBurstAt(dy: Int32, location: GlobalPoint) {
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
        currentPosition = GlobalPoint(x: 500, y: 500)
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
    var activationMatchPolicy: ActivationMatchPolicy = .exact
    var tapToShowHints = true
    var activationTapThreshold = ActivationGestureDetector.defaultTapThreshold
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

    var pausePreparationCallCount = 0
    var resumePreparationCallCount = 0
    var invalidatePreparationCallCount = 0

    var activateCallCount = 0
    var deactivateCallCount = 0
    var handleCharCallCount = 0
    var handleCharCalledWith: [Character] = []
    var handleBackspaceCallCount = 0

    // Configurable return values
    var handleCharReturnValue = true
    var handleBackspaceReturnValue = true

    var handleActionKeyCallCount = 0
    var handleActionKeyReturnValue = false

    func pausePreparation() {
        pausePreparationCallCount += 1
    }

    func resumePreparation() {
        resumePreparationCallCount += 1
    }

    func invalidatePreparation() {
        invalidatePreparationCallCount += 1
    }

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

    func handleActionKey() -> Bool {
        handleActionKeyCallCount += 1
        return handleActionKeyReturnValue
    }

    func reset() {
        isActive = false
        activateCallCount = 0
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
    var allowsMovement = false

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
    var drainCallCount = 0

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

    func drain() async {
        drainCallCount += 1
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
        drainCallCount = 0
    }
}
