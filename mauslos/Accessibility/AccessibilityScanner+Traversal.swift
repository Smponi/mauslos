import CoreGraphics
import Foundation

extension AccessibilityScanner {
    func scan(
        node: Node,
        request: ScanRequest,
        depth: Int,
        isWebContent: Bool,
        state: inout ScanState<Node>
    )
        throws {
        try checkpoint(request)
        guard depth < request.configuration.maxDepth,
              state.targets.count < request.configuration.maxResults,
              state.traversedNodes.insert(node).inserted
        else {
            return
        }

        state.visitedNodes += 1
        guard let snapshot = nodeSnapshot(node, state: &state),
              !snapshot.isHidden,
              !ignoredRoles.contains(snapshot.role)
        else {
            return
        }

        // Chromium fast paths apply below an AXWebArea only; the web area itself keeps the generic rules.
        let inChromiumWebContent = isWebContent && request.configuration.isChromiumBased
        if inChromiumWebContent, isClippedAway(snapshot.frame) {
            return
        }

        let resultCountBeforeNode = state.targets.count
        appendTargetIfNeeded(
            node,
            snapshot: snapshot,
            request: request,
            inChromiumWebContent: inChromiumWebContent,
            state: &state
        )
        publishIfNeeded(request, state: &state)
        guard !stopRecursionRoles.contains(snapshot.role) else {
            return
        }

        let scansWebContent = isWebContent || snapshot.role == "AXWebArea"
        for child in preferredChildren(of: snapshot) {
            let preservesDepth = scansWebContent &&
                (snapshot.role == "AXGroup" || snapshot.role == "AXGenericElement")
            try scan(
                node: child,
                request: request,
                depth: snapshot.role == "AXWebArea" ? 0 : (preservesDepth ? depth : depth + 1),
                isWebContent: scansWebContent,
                state: &state
            )
        }

        if request.configuration.scope == .scrollAreas,
           snapshot.role == "AXWebArea",
           state.targets.count == resultCountBeforeNode {
            appendScrollFallback(node: node, snapshot: snapshot, request: request, state: &state)
        }
    }

    func nodeSnapshot(
        _ node: Node,
        using plan: AXAttributePlan? = nil,
        state: inout ScanState<Node>
    )
        -> AXNodeSnapshot<Node>? {
        let plan = plan ?? state.scanPlan
        let cacheKey = SnapshotCacheKey(node: node, plan: plan)
        if let cached = state.snapshots[cacheKey] {
            return cached
        }
        state.axRequestedAttributes += plan.requestedAttributeCount
        let snapshot = axCall(state: &state, isBatch: true) {
            transport.snapshot(of: node, using: plan)
        }
        if let snapshot {
            state.snapshots[cacheKey] = snapshot
        }
        return snapshot
    }

    func appendTargetIfNeeded(
        _ node: Node,
        snapshot: AXNodeSnapshot<Node>,
        request: ScanRequest,
        inChromiumWebContent: Bool,
        state: inout ScanState<Node>
    ) {
        guard snapshot.role != "AXWindow",
              let frame = snapshot.frame,
              frame.width > 2,
              frame.height > 2,
              request.desktop.accessibilityFrames.contains(where: { $0.intersects(frame) })
        else {
            return
        }

        guard let kind = targetKind(
            node,
            snapshot: snapshot,
            frame: frame,
            configuration: request.configuration,
            inChromiumWebContent: inChromiumWebContent,
            state: &state
        )
        else {
            return
        }

        if state.firstResultAt == nil {
            state.firstResultAt = clock.now()
            AccessibilityScanInstrumentation.firstUsefulResult()
        }
        let targetID = UUID()
        state.targetNodes[targetID] = node
        state.targets.append(TargetSnapshot(
            id: targetID,
            identity: TargetIdentity(
                pid: request.pid,
                role: snapshot.role,
                subrole: snapshot.subrole,
                accessibilityIdentifier: snapshot.accessibilityIdentifier,
                expectedFrame: frame,
                menuPath: []
            ),
            kind: kind,
            frame: frame,
            hint: "",
            label: snapshot.label,
            role: snapshot.role,
            breadcrumb: [],
            shortcut: nil,
            isTextElement: snapshot.isTextElement
        ))
    }

    func targetKind(
        _ node: Node,
        snapshot: AXNodeSnapshot<Node>,
        frame: CGRect,
        configuration: AccessibilityScanConfiguration,
        inChromiumWebContent: Bool,
        state: inout ScanState<Node>
    )
        -> AccessibilityTargetKind? {
        switch configuration.scope {
        case .hints,
             .actions:
            isClickable(
                node,
                snapshot: snapshot,
                configuration: configuration,
                inChromiumWebContent: inChromiumWebContent,
                state: &state
            ) ? .clickable : nil
        case .scrollAreas:
            frame.width >= 50 && frame.height >= 50 && isScrollable(
                node,
                snapshot: snapshot,
                inChromiumWebContent: inChromiumWebContent,
                state: &state
            ) ? .scrollArea : nil
        }
    }

    func isClickable(
        _ node: Node,
        snapshot: AXNodeSnapshot<Node>,
        configuration: AccessibilityScanConfiguration,
        inChromiumWebContent: Bool,
        state: inout ScanState<Node>
    )
        -> Bool {
        if alwaysClickableRoles.contains(snapshot.role) {
            return true
        }
        // Chromium reports AXPress only on the element that owns the click handler, never on its text nodes:
        // the lookup for web static text is one IPC call that cannot match.
        let pressIsImpossible = inChromiumWebContent && snapshot.role == "AXStaticText"
        if !pressIsImpossible,
           !actions(node, snapshot: snapshot, state: &state).isDisjoint(with: clickableActions) {
            return true
        }
        guard configuration.experimentalHeuristicsEnabled, let frame = snapshot.frame else {
            return false
        }
        let buttonSized = frame.width >= 16 && frame.width <= 400 && frame.height >= 16 && frame.height <= 60
        if buttonSized && snapshot.isFocusable && (snapshot.role == "AXGroup" || snapshot.role == "AXImage") {
            return true
        }
        return snapshot.domClasses.contains { domClass in
            let value = domClass.lowercased()
            return clickableDOMPatterns.contains { value.contains($0) }
        }
    }

    func isScrollable(
        _ node: Node,
        snapshot: AXNodeSnapshot<Node>,
        inChromiumWebContent: Bool,
        state: inout ScanState<Node>
    )
        -> Bool {
        if scrollableRoles.contains(snapshot.role) ||
            snapshot.hasVerticalScrollBar || snapshot.hasHorizontalScrollBar {
            return true
        }
        // Chromium's AX action list has press, increment, decrement and show-menu only — no page-scroll action.
        if !inChromiumWebContent,
           !actions(node, snapshot: snapshot, state: &state).isDisjoint(with: scrollActions) {
            return true
        }
        return (snapshot.role == "AXGroup" || snapshot.role == "AXGenericElement") &&
            (snapshot.frame?.width ?? 0) >= 200 &&
            (snapshot.frame?.height ?? 0) >= 200 &&
            snapshot.totalChildCount >= 15
    }

    /// Chromium reports clipped bounds: a node scrolled fully out of a clipping ancestor keeps one point in the
    /// clipped dimension, and so does everything below it. A size of exactly zero is a wrapper without a box of
    /// its own whose positioned children can still be visible, so it never prunes.
    func isClippedAway(_ frame: CGRect?) -> Bool {
        guard let frame else {
            return false
        }
        return (frame.width > 0 && frame.width <= 1) || (frame.height > 0 && frame.height <= 1)
    }

    func appendScrollFallback(
        node: Node,
        snapshot: AXNodeSnapshot<Node>,
        request: ScanRequest,
        state: inout ScanState<Node>
    ) {
        guard let frame = snapshot.frame,
              frame.width >= 50,
              frame.height >= 50,
              request.desktop.accessibilityFrames.contains(where: { $0.intersects(frame) })
        else {
            return
        }
        if state.firstResultAt == nil {
            state.firstResultAt = clock.now()
            AccessibilityScanInstrumentation.firstUsefulResult()
        }
        let targetID = UUID()
        state.targetNodes[targetID] = node
        state.targets.append(TargetSnapshot(
            id: targetID,
            identity: TargetIdentity(
                pid: request.pid,
                role: snapshot.role,
                subrole: snapshot.subrole,
                accessibilityIdentifier: snapshot.accessibilityIdentifier,
                expectedFrame: frame,
                menuPath: []
            ),
            kind: .scrollArea,
            frame: frame,
            hint: "",
            label: snapshot.label,
            role: snapshot.role,
            breadcrumb: [],
            shortcut: nil,
            isTextElement: false
        ))
    }

    func actions(
        _ node: Node,
        snapshot: AXNodeSnapshot<Node>,
        state: inout ScanState<Node>
    )
        -> Set<String> {
        if !snapshot.actions.isEmpty {
            return snapshot.actions
        }
        if let cached = state.actions[node] {
            return cached
        }
        let result = axCall(state: &state) {
            transport.actions(of: node)
        }
        state.actions[node] = result
        return result
    }

    func preferredChildren(of snapshot: AXNodeSnapshot<Node>) -> [Node] {
        snapshot.visibleChildren ?? snapshot.children
    }

    func deduplicate(_ targets: [TargetSnapshot], scope: AccessibilityScanScope) -> [TargetSnapshot] {
        let menuTargets = targets.filter { $0.frame == nil }
        let framedTargets = targets.filter { $0.frame != nil }.sorted { lhs, rhs in
            if scope == .scrollAreas {
                return area(of: lhs) < area(of: rhs)
            }
            let lhsHasLabel = (lhs.label?.count ?? 0) >= 3
            let rhsHasLabel = (rhs.label?.count ?? 0) >= 3
            if lhsHasLabel != rhsHasLabel {
                return lhsHasLabel
            }
            return area(of: lhs) < area(of: rhs)
        }
        var unique: [TargetSnapshot] = []
        for target in framedTargets {
            guard let frame = target.frame else {
                continue
            }
            let duplicate = unique.contains { existing in
                guard let existingFrame = existing.frame else {
                    return false
                }
                return abs(existingFrame.midX - frame.midX) + abs(existingFrame.midY - frame.midY) < 15
            }
            if !duplicate {
                unique.append(target)
            }
        }
        return unique + menuTargets
    }

    func area(of target: TargetSnapshot) -> CGFloat {
        guard let frame = target.frame else {
            return 0
        }
        return frame.width * frame.height
    }

    func assignHints(to targets: [TargetSnapshot], characters: String) -> [TargetSnapshot] {
        let hintableTargets = targets.filter { $0.kind != .menuItem }
        let base = Array(characters.isEmpty ? "asdfghjkl" : characters.lowercased())
        guard !base.isEmpty else {
            return targets
        }
        let length = hintableTargets.count > base.count * base.count ? 3 : (hintableTargets.count > base.count ? 2 : 1)
        var hints = generateHints(base: base, length: length, count: hintableTargets.count).makeIterator()
        return targets.map { target in
            guard target.kind != .menuItem, let hint = hints.next() else {
                return target
            }
            var updated = target
            updated.hint = hint
            return updated
        }
    }

    func generateHints(base: [Character], length: Int, count: Int) -> [String] {
        var hints: [String] = []
        func append(prefix: String, remaining: Int) {
            guard hints.count < count else {
                return
            }
            if remaining == 0 {
                hints.append(prefix)
                return
            }
            for character in base where hints.count < count {
                append(prefix: prefix + String(character), remaining: remaining - 1)
            }
        }
        append(prefix: "", remaining: length)
        return hints
    }
}
