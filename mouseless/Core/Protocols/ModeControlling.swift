//
//  ModeControlling.swift
//  mouseless
//
//  Protocols for mode controller abstraction
//

import CoreGraphics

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
