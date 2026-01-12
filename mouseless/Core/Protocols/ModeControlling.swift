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
