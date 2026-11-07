import Cocoa
import CoreGraphics

// MARK: - EventTapManager + Activation

/// Main-side half of the command layer (ADR 0008): the router decides entry, staying, pairing and the tap gesture
/// (`InputRouter`); main stops motion when the layer closes or a paired key goes up.
extension EventTapManager {
    /// Ends the layer and any motion it started. Keys still down stay paired in the router, so their key-ups and
    /// auto-repeats never reach the app.
    func leaveCommandLayer() {
        withModeTransaction {
            mode = .inactive
            guard !movementVectors.isEmpty || !scrollVectors.isEmpty else {
                return
            }
            movementVectors.removeAll()
            scrollVectors.removeAll()
            stopMotion()
        }
    }

    func stopContinuousAction(for keyCode: UInt16) {
        let stoppedMovement = movementVectors.removeValue(forKey: keyCode) != nil
        let stoppedScroll = scrollVectors.removeValue(forKey: keyCode) != nil
        guard stoppedMovement || stoppedScroll, movementVectors.isEmpty, scrollVectors.isEmpty else {
            return
        }
        stopMotion()
    }
}
