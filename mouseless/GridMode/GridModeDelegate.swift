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

    /// Called when a specific position is selected and click should be performed
    func gridModeDidSelectPosition(_ point: GlobalPoint, action: GridClickAction)

    /// Called when click should be performed at current cursor position
    func gridModeDidClick(action: GridClickAction)

    /// Called when grid mode is cancelled (ESC pressed)
    func gridModeDidCancel()
}
