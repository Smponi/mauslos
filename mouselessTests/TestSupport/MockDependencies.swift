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
    var moveToCalledWith: [GlobalPoint] = []
    var moveByCalledWith: [CGVector] = []
    var adoptedPositions: [GlobalPoint] = []
    var clicks: [(click: MouseClick, location: GlobalPoint?)] = []
    var scrolls: [(dx: Int32, dy: Int32, location: GlobalPoint?)] = []
    var scrollBurstAtCalledWith: [(dy: Int32, location: GlobalPoint)] = []
    var invalidatePositionCacheCallCount = 0

    var moveToCallCount: Int {
        moveToCalledWith.count
    }

    var clickCallCount: Int {
        clicks.count { $0.click.button == .left }
    }

    var rightClickCallCount: Int {
        clicks.count { $0.click.button == .right }
    }

    func moveTo(_ point: GlobalPoint) {
        moveToCalledWith.append(point)
        currentPosition = point
    }

    func move(by delta: CGVector) {
        moveByCalledWith.append(delta)
        currentPosition = currentPosition.offset(by: delta)
    }

    func adoptPosition(_ point: GlobalPoint) {
        adoptedPositions.append(point)
        currentPosition = point
    }

    func click(_ click: MouseClick, at location: GlobalPoint?) {
        clicks.append((click, location))
    }

    func scroll(dx: Int32, dy: Int32, at location: GlobalPoint?) {
        scrolls.append((dx, dy, location))
    }

    func scrollBurstAt(dy: Int32, location: GlobalPoint) {
        scrollBurstAtCalledWith.append((dy, location))
    }

    func invalidatePositionCache() {
        invalidatePositionCacheCallCount += 1
    }
}

// MARK: - ManualFrameDriver

/// Frame clock driven by the test: `fire(at:)` delivers one frame.
final class ManualFrameDriver: FrameDriving {
    var onFrame: ((FrameTick) -> Void)?
    private(set) var displayID: CGDirectDisplayID?
    private(set) var isRunning = false
    private(set) var startCount = 0
    private(set) var retargets: [CGDirectDisplayID?] = []

    func start(on displayID: CGDirectDisplayID?) {
        if isRunning {
            guard displayID != self.displayID else {
                return
            }
            retargets.append(displayID)
        } else {
            startCount += 1
        }
        isRunning = true
        self.displayID = displayID
    }

    func stop() {
        isRunning = false
        displayID = nil
    }

    /// One frame whose pixels appear at `time` after a vsync `interval` earlier.
    func fire(at time: CFTimeInterval, interval: CFTimeInterval = 1.0 / 120) {
        guard isRunning else {
            return
        }
        onFrame?(FrameTick(timestamp: time - interval, targetTimestamp: time))
    }
}

// MARK: - MockSettings

final class MockSettings: SettingsProviding {
    var pointerSpeed = PointerSpeed.defaultValue
    var pointerAcceleration = true
    var activationModifiers: ActivationModifierSet = .default
    var activationMatchPolicy: ActivationMatchPolicy = .exact
    var tapToShowHints = true
    var activationTapThreshold = ActivationGestureDetector.defaultTapThreshold
    var hintCharacters = "asdfghjkl"
    var hintScanningDepth = 15
    var gridRightClickModifier: ModifierKey = .control
    var loggingEnabled = false
    var loggingLevel = 0
    var modeClickConfig: ModeClickConfig = .default
    var scrollSpeed = 5.0
    var scrollAcceleration = true
    var scrollAccelerationMax = 3.0
    var keyMapping: [UInt16: MouseAction] = [
        0x04: .moveLeft, // H
        0x26: .moveDown, // J
        0x28: .moveUp, // K
        0x25: .moveRight, // L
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
    var offersClickIntent = true
    var flagsChanges: [CGEventFlags] = []
    var pointerMoves: [GlobalPoint] = []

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

    func handleFlagsChanged(_ flags: CGEventFlags) {
        flagsChanges.append(flags)
    }

    func pointerDidMove(to point: GlobalPoint) {
        pointerMoves.append(point)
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
