import Foundation

extension AccessibilityScanner {
    func scanMenu(
        node: Node,
        request: ScanRequest,
        breadcrumb: [String],
        isAppleMenu: Bool,
        includeSystemMenu: Bool,
        state: inout ScanState<Node>
    )
        throws {
        try checkpoint(request)
        guard let snapshot = nodeSnapshot(node, using: .menuDiscovery, state: &state), !snapshot.isHidden else {
            return
        }

        for (index, child) in snapshot.children.enumerated() {
            try checkpoint(request)
            guard let childSnapshot = nodeSnapshot(child, using: .menuDiscovery, state: &state) else {
                continue
            }
            let title = childSnapshot.label ?? ""
            let childBreadcrumb = title.isEmpty ? breadcrumb : breadcrumb + [title]
            let childIsAppleMenu = isAppleMenu ||
                (childSnapshot.role == "AXMenuBarItem" && index == 0 && breadcrumb.isEmpty)

            switch childSnapshot.role {
            case "AXMenuBarItem",
                 "AXMenu":
                try scanMenu(
                    node: child,
                    request: request,
                    breadcrumb: childBreadcrumb,
                    isAppleMenu: childIsAppleMenu,
                    includeSystemMenu: includeSystemMenu,
                    state: &state
                )
            case "AXMenuItem":
                if childSnapshot.isEnabled,
                   !title.isEmpty,
                   !title.allSatisfy({ $0 == "-" }),
                   includeSystemMenu || !isAppleMenu {
                    appendMenuTarget(
                        snapshot: childSnapshot,
                        request: request,
                        breadcrumb: breadcrumb,
                        fullPath: childBreadcrumb,
                        state: &state
                    )
                    publishIfNeeded(request, state: &state)
                }
                if !childSnapshot.children.isEmpty {
                    try scanMenu(
                        node: child,
                        request: request,
                        breadcrumb: childBreadcrumb,
                        isAppleMenu: childIsAppleMenu,
                        includeSystemMenu: includeSystemMenu,
                        state: &state
                    )
                }
            default:
                continue
            }
        }
    }

    func appendMenuTarget(
        snapshot: AXNodeSnapshot<Node>,
        request: ScanRequest,
        breadcrumb: [String],
        fullPath: [String],
        state: inout ScanState<Node>
    ) {
        if state.firstResultAt == nil {
            state.firstResultAt = clock.now()
            AccessibilityScanInstrumentation.firstUsefulResult()
        }
        state.targets.append(TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: request.pid,
                role: snapshot.role,
                subrole: snapshot.subrole,
                accessibilityIdentifier: snapshot.accessibilityIdentifier,
                expectedFrame: nil,
                menuPath: fullPath
            ),
            kind: .menuItem,
            frame: nil,
            hint: "",
            label: snapshot.label,
            role: snapshot.role,
            breadcrumb: breadcrumb,
            shortcut: snapshot.shortcut,
            isTextElement: true
        ))
    }
}
