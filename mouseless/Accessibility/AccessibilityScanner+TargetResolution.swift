import CoreGraphics
import Foundation

extension AccessibilityScanner {
    func resolveScreenTarget(
        _ target: TargetSnapshot,
        in application: Node,
        deadline: ContinuousClock.Instant?
    )
        -> (node: Node, frame: CGRect?)? {
        guard let registered = registeredTargets[target.id], registered.target == target,
              !Task.isCancelled, !isExpired(deadline),
              let snapshot = transport.snapshot(of: registered.node, using: .screenTargetResolution),
              !snapshot.isHidden, snapshot.isEnabled,
              screenIdentityMatches(snapshot, target: target),
              let frame = snapshot.frame, let expectedFrame = target.frame,
              abs(frame.midX - expectedFrame.midX) <= 8, abs(frame.midY - expectedFrame.midY) <= 8,
              frame.width > 2, frame.height > 2,
              !Task.isCancelled, !isExpired(deadline),
              hitMatches(registered.node, frame: frame, application: application, deadline: deadline)
        else {
            return nil
        }
        return (registered.node, frame)
    }

    /// Hit testing verifies visibility/occlusion; only the exact registered AX object may authorize an action.
    func hitMatches(
        _ node: Node,
        frame: CGRect,
        application: Node,
        deadline: ContinuousClock.Instant?,
        recordCall: () -> Void = {}
    )
        -> Bool {
        recordCall()
        guard !Task.isCancelled, !isExpired(deadline),
              var candidate = transport.element(at: CGPoint(x: frame.midX, y: frame.midY), in: application)
        else {
            return false
        }
        for _ in 0..<5 {
            guard !Task.isCancelled, !isExpired(deadline) else {
                return false
            }
            if candidate == node {
                return true
            }
            recordCall()
            guard let parent = transport.parent(of: candidate) else {
                return false
            }
            candidate = parent
        }
        return false
    }

    func resolveMenuTarget(_ target: TargetSnapshot, in application: Node) -> Node? {
        guard let menuBar = transport.menuBar(of: application) else {
            return nil
        }
        return findMenuTarget(
            in: menuBar,
            path: target.identity.menuPath,
            pathIndex: 0,
            expectedRole: target.identity.role,
            depth: 0
        )
    }

    func findMenuTarget(
        in node: Node,
        path: [String],
        pathIndex: Int,
        expectedRole: String,
        depth: Int
    )
        -> Node? {
        guard depth < 30, let snapshot = transport.snapshot(of: node, using: .menuTargetResolution) else {
            return nil
        }
        let matchesCurrent = pathIndex < path.count && snapshot.label == path[pathIndex]
        let nextIndex = matchesCurrent ? pathIndex + 1 : pathIndex
        if nextIndex == path.count, snapshot.role == expectedRole {
            return node
        }

        for child in snapshot.children {
            if let result = findMenuTarget(
                in: child,
                path: path,
                pathIndex: nextIndex,
                expectedRole: expectedRole,
                depth: depth + 1
            ) {
                return result
            }
        }
        return nil
    }

    func screenIdentityMatches(_ current: AXNodeSnapshot<Node>, target: TargetSnapshot) -> Bool {
        guard current.role == target.identity.role,
              current.subrole == target.identity.subrole,
              current.label == target.label
        else {
            return false
        }
        if let expectedIdentifier = target.identity.accessibilityIdentifier {
            return current.accessibilityIdentifier == expectedIdentifier
        }
        guard current.accessibilityIdentifier == nil,
              let expectedLabel = target.label,
              !expectedLabel.isEmpty
        else {
            return false
        }
        return current.label == expectedLabel
    }
}
