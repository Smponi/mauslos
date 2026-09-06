//
//  ModeControlling.swift
//  mouseless
//
//  Protocols for mode controller abstraction
//

import CoreGraphics

// MARK: - HintModeControlling

protocol HintModeControlling: AnyObject {
    var delegate: HintModeDelegate? { get set }
    var isActive: Bool { get }
    func activate()
    func deactivate()
    func drain() async
    func startPreparation()
    func stopPreparation()
    func pausePreparation()
    func resumePreparation()
    func invalidatePreparation()
    func handleChar(_ char: Character) -> Bool
    func handleBackspace() -> Bool
    func handleActionKey() -> Bool
}

// MARK: - GridModeControlling

protocol GridModeControlling: AnyObject {
    var delegate: GridModeDelegate? { get set }
    var isActive: Bool { get }
    var allowsMovement: Bool { get }
    func activate()
    func deactivate()
    func drain() async
    func handleKeyCode(_ keyCode: UInt16, modifiers: CGEventFlags) -> Bool
    func handleBackspace() -> Bool
}

extension GridModeControlling {
    func drain() async {}
}

extension HintModeControlling {
    func startPreparation() {}
    func stopPreparation() {}
    func pausePreparation() {}
    func resumePreparation() {}
    func invalidatePreparation() {}
    func drain() async {}
}
