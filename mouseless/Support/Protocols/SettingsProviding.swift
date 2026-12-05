//
//  SettingsProviding.swift
//  mouseless
//
//  Protocol for settings abstraction
//

import CoreGraphics
import Foundation

protocol SettingsProviding: AnyObject {
    /// Keyboard pointer cruise speed in points per second (`PointerMotionProfile`).
    var pointerSpeed: Double { get }
    /// Hold-time ramp from 0.4× to 4× `pointerSpeed`; off = constant speed.
    var pointerAcceleration: Bool { get }
    var activationModifiers: ActivationModifierSet { get }
    var activationModifierFlags: CGEventFlags { get }
    var activationMatchPolicy: ActivationMatchPolicy { get }
    /// Tap the activation modifiers alone to show hints (hold = command layer).
    var tapToShowHints: Bool { get }
    var activationTapThreshold: Double { get }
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
    func action(for keyCode: UInt16) -> MouseAction?

    // MARK: - VIM Mode

    var vimModeConfig: VIMModeConfig { get }
    var vimModeEnabled: Bool { get }

    // MARK: - Action Mode

    var actionModeIncludeSystemMenu: Bool { get }
    var actionModeShowHintLabels: Bool { get }
    var actionModeIncludeMenuBar: Bool { get }

    // MARK: - Hint Labels

    var hintLabelScale: Double { get }

    // MARK: - Mode Enable/Disable

    var hintModeEnabled: Bool { get }
    var gridModeEnabled: Bool { get }
    var actionModeEnabled: Bool { get }
    var scrollModeEnabled: Bool { get }

    // MARK: - Drag Mode

    var dragModeModifierFlags: CGEventFlags { get }

    // MARK: - Electron/Chromium Support

    var electronAccessibilityEnabled: Bool { get }

    // MARK: - Experimental Heuristics

    var experimentalHeuristicsEnabled: Bool { get }

    // MARK: - Animations

    var animationsEnabled: Bool { get }
}
