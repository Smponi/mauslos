import CoreGraphics
import Dispatch
import Foundation

/// Deep Accessibility module. Its custom serial executor keeps blocking AX IPC off
/// the MainActor and off Swift's cooperative global executor.
actor AccessibilityScanner<Transport: AccessibilityTransport, Clock: AccessibilityScanClock>: AccessibilityAccessing {
    // MARK: - Lifecycle

    init(transport: Transport, clock: Clock) {
        self.transport = transport
        self.clock = clock
    }

    // MARK: - Actor Executor

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    // MARK: - AccessibilityScanning

    func scan(_ request: ScanRequest) throws -> ScanSnapshot {
        let startedAt = clock.now()
        var state = ScanState<Node>()
        try checkpoint(request)

        let application = axCall(state: &state) {
            transport.application(pid: request.pid)
        }
        if request.configuration.electronAccessibilityEnabled {
            axCall(state: &state) {
                transport.enableBrowserAccessibility(for: application)
            }
        }

        let windows = axCall(state: &state) {
            transport.windows(of: application)
        }
        let roots = windows.isEmpty ? [application] : windows
        for root in roots {
            try scan(
                node: root,
                request: request,
                depth: 0,
                state: &state
            )
        }

        let targets = assignHints(to: deduplicate(state.targets), characters: request.configuration.hintCharacters)
        let finishedAt = clock.now()
        return ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: targets,
            metrics: ScanMetrics(
                totalDurationNanoseconds: nanoseconds(from: startedAt, to: finishedAt),
                firstUsefulResultNanoseconds: state.firstResultAt.map { nanoseconds(from: startedAt, to: $0) },
                visitedNodes: state.visitedNodes,
                axCalls: state.axCalls,
                axBatchCalls: state.axBatchCalls,
                resultCount: targets.count,
                mainThreadAXCalls: state.mainThreadAXCalls
            )
        )
    }

    // MARK: - AccessibilityTargetPerforming

    func perform(_ request: TargetOperationRequest) -> TargetOperationResult {
        guard !Task.isCancelled, !isExpired(request.deadline) else {
            return .staleTarget
        }
        let application = transport.application(pid: request.target.identity.pid)
        guard let expectedFrame = request.target.identity.expectedFrame,
              let node = transport.element(at: CGPoint(x: expectedFrame.midX, y: expectedFrame.midY), in: application),
              let snapshot = transport.snapshot(of: node),
              snapshot.role == request.target.identity.role,
              let currentFrame = snapshot.frame,
              currentFrame.intersects(expectedFrame.insetBy(dx: -8, dy: -8))
        else {
            return .staleTarget
        }

        switch request.operation {
        case .validate:
            return .valid(frame: currentFrame)
        case .press,
             .showMenu:
            return transport.perform(request.operation, on: node) ? .performed : .unsupported
        }
    }

    // MARK: - Private

    private typealias Node = Transport.Node

    private struct ScanState<Node: Hashable> {
        var targets: [TargetSnapshot] = []
        var visitedNodes = 0
        var axCalls = 0
        var axBatchCalls = 0
        var mainThreadAXCalls = 0
        var firstResultAt: ContinuousClock.Instant?
        var snapshots: [Node: AXNodeSnapshot<Node>] = [:]
    }

    private nonisolated let executor = DispatchSerialQueue(
        label: "com.phil.mouseless.accessibility-scan",
        qos: .userInitiated
    )
    private let transport: Transport
    private let clock: Clock

    private let alwaysClickableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXTextField", "AXMenuButton", "AXSlider", "AXMenuItem", "AXTabButton",
        "AXOutlineRow", "AXTreeItem", "AXListItem", "AXTab", "AXTabGroup",
        "AXDisclosureTriangle", "AXComboBox", "AXIncrementor", "AXColorWell",
    ]
    private let ignoredRoles: Set<String> = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler", "AXValueIndicator",
        "AXMatte", "AXLayoutArea", "AXLayoutItem",
    ]
    private let stopRecursionRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXTextField", "AXMenuButton", "AXSlider", "AXTextArea",
    ]

    private func scan(
        node: Node,
        request: ScanRequest,
        depth: Int,
        state: inout ScanState<Node>
    ) throws {
        try checkpoint(request)
        guard depth < request.configuration.maxDepth, state.targets.count < 300 else {
            return
        }

        state.visitedNodes += 1
        guard let snapshot = nodeSnapshot(node, state: &state),
              !snapshot.isHidden,
              !ignoredRoles.contains(snapshot.role)
        else {
            return
        }

        appendTargetIfNeeded(snapshot, request: request, state: &state)
        guard !stopRecursionRoles.contains(snapshot.role) else {
            return
        }

        let children = preferredChildren(of: snapshot)
        for child in children {
            try scan(node: child, request: request, depth: depth + 1, state: &state)
        }
    }

    private func nodeSnapshot(_ node: Node, state: inout ScanState<Node>) -> AXNodeSnapshot<Node>? {
        if let cached = state.snapshots[node] {
            return cached
        }
        let snapshot = axCall(state: &state, isBatch: true) {
            transport.snapshot(of: node)
        }
        if let snapshot {
            state.snapshots[node] = snapshot
        }
        return snapshot
    }

    private func appendTargetIfNeeded(
        _ snapshot: AXNodeSnapshot<Node>,
        request: ScanRequest,
        state: inout ScanState<Node>
    ) {
        guard request.configuration.scope == .hints,
              alwaysClickableRoles.contains(snapshot.role) || snapshot.actions.contains("AXPress"),
              snapshot.role != "AXWindow",
              let frame = snapshot.frame,
              frame.width > 2,
              frame.height > 2,
              request.desktop.accessibilityFrames.contains(where: { $0.intersects(frame) })
        else {
            return
        }

        if state.firstResultAt == nil {
            state.firstResultAt = clock.now()
        }
        state.targets.append(TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: request.pid,
                role: snapshot.role,
                subrole: snapshot.subrole,
                accessibilityIdentifier: snapshot.accessibilityIdentifier,
                expectedFrame: frame,
                menuPath: []
            ),
            kind: .clickable,
            frame: frame,
            hint: "",
            label: snapshot.label,
            role: snapshot.role,
            breadcrumb: [],
            shortcut: nil,
            isTextElement: snapshot.isTextElement
        ))
    }

    private func preferredChildren(of snapshot: AXNodeSnapshot<Node>) -> [Node] {
        guard let visible = snapshot.visibleChildren, !visible.isEmpty else {
            return snapshot.children
        }
        var seen = Set(visible)
        return visible + snapshot.children.filter { seen.insert($0).inserted }
    }

    private func deduplicate(_ targets: [TargetSnapshot]) -> [TargetSnapshot] {
        var unique: [TargetSnapshot] = []
        for target in targets {
            guard let frame = target.frame else {
                unique.append(target)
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
        return unique
    }

    private func assignHints(to targets: [TargetSnapshot], characters: String) -> [TargetSnapshot] {
        let base = Array(characters.isEmpty ? "asdfghjkl" : characters.lowercased())
        guard !base.isEmpty else {
            return targets
        }
        let length = targets.count > base.count * base.count ? 3 : (targets.count > base.count ? 2 : 1)
        let hints = generateHints(base: base, length: length, count: targets.count)
        return zip(targets, hints).map { target, hint in
            var copy = target
            copy.hint = hint
            return copy
        }
    }

    private func generateHints(base: [Character], length: Int, count: Int) -> [String] {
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

    private func checkpoint(_ request: ScanRequest) throws {
        if Task.isCancelled {
            throw AccessibilityScanError.cancelled
        }
        if isExpired(request.deadline) {
            throw AccessibilityScanError.deadlineExceeded
        }
    }

    private func isExpired(_ deadline: ContinuousClock.Instant?) -> Bool {
        guard let deadline else {
            return false
        }
        return clock.now() >= deadline
    }

    private func axCall<Result>(
        state: inout ScanState<Node>,
        isBatch: Bool = false,
        _ operation: () -> Result
    ) -> Result {
        state.axCalls += 1
        if isBatch {
            state.axBatchCalls += 1
        }
        if Thread.isMainThread {
            state.mainThreadAXCalls += 1
        }
        return operation()
    }

    private func nanoseconds(
        from start: ContinuousClock.Instant,
        to end: ContinuousClock.Instant
    ) -> UInt64 {
        let components = start.duration(to: end).components
        let seconds = UInt64(max(0, components.seconds))
        let attoseconds = UInt64(max(0, components.attoseconds))
        return seconds * 1_000_000_000 + attoseconds / 1_000_000_000
    }
}
