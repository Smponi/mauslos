//
//  GridModeDelegate.swift
//  mouseless
//
//  Protocol for Grid Mode callbacks
//

import CoreGraphics

protocol GridModeDelegate: AnyObject {
    /// Called when cursor should move to a position (cell center, global coordinates)
    func gridModeDidMoveCursor(to point: GlobalPoint)

    /// The user finished: Space/Return (at the pointer) or a position key, with the intent of the modifiers held.
    /// Grid has already deactivated.
    func gridModeDidCommit(_ commit: GridCommit)

    /// Called when grid mode is cancelled (ESC pressed)
    func gridModeDidCancel()
}
