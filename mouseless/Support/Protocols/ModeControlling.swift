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
    /// Mouse activity the event tap records off main; nil = the manager keeps its own (tests).
    var preparationActivity: PreparationActivity? { get }
    func handleChar(_ char: Character) -> Bool
    func handleBackspace() -> Bool
    func handleActionKey() -> Bool
}

// MARK: - GridModeControlling

protocol GridModeControlling: AnyObject {
    var delegate: GridModeDelegate? { get set }
    var isActive: Bool { get }
    var allowsMovement: Bool { get }
    /// False while Grid picks a drag source/target (no click, so no intent strip or aim mark).
    var offersClickIntent: Bool { get set }
    func activate()
    func deactivate()
    func drain() async
    func handleKeyCode(_ keyCode: UInt16, modifiers: CGEventFlags) -> Bool
    /// Modifier state while Grid is open (flagsChanged); drives the intent strip.
    func handleFlagsChanged(_ flags: CGEventFlags)
    /// The pointer moved while a cell is chosen (nudging); the aim mark follows.
    func pointerDidMove(to point: GlobalPoint)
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

    var preparationActivity: PreparationActivity? {
        nil
    }
}
