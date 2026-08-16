import CoreGraphics
import Foundation

extension AccessibilityScanner {
    func resolveScreenTarget(
        _ target: TargetSnapshot,
        in application: Node
    )
        -> (node: Node, frame: CGRect?)? {
        guard let expectedFrame = target.identity.expectedFrame,
              var candidate = transport.element(
                  at: CGPoint(x: expectedFrame.midX, y: expectedFrame.midY),
                  in: application
              )
        else {
            return nil
        }

        for _ in 0..<5 {
            if let snapshot = transport.snapshot(of: candidate, using: .screenTargetResolution),
               screenIdentityMatches(snapshot, target: target),
               let frame = snapshot.frame,
               frame.intersects(expectedFrame.insetBy(dx: -8, dy: -8)) {
                return (candidate, frame)
            }
            guard let parent = transport.parent(of: candidate) else {
                return nil
            }
            candidate = parent
        }
        return nil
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
              current.subrole == target.identity.subrole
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
