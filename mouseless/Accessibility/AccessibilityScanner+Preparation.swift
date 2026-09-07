import CoreGraphics
import Foundation

extension AccessibilityScanner {
    struct RegisteredTarget {
        let node: Node
        let target: TargetSnapshot
    }

    struct HintPreparation {
        let token: UUID
        let request: ScanRequest
        let window: Node
        let windows: [Node]
        let candidates: [RegisteredTarget]
        let createdAt: ContinuousClock.Instant
    }

    func retainTargets(_ targets: [TargetSnapshot], nodes: [UUID: Node], session: UUID = UUID()) {
        if registrationSessions[session] == nil {
            registrationSessions[session] = []
            registrationBatches.append(session)
        }
        for target in targets {
            guard let node = nodes[target.id] else {
                continue
            }
            registeredTargets[target.id] = RegisteredTarget(node: node, target: target)
            registrationSessions[session, default: []].insert(target.id)
        }
        while registrationBatches.count > 4 {
            let expired = registrationBatches.removeFirst()
            for id in registrationSessions.removeValue(forKey: expired) ?? [] {
                registeredTargets[id] = nil
            }
        }
    }

    func prepareHints(_ request: ScanRequest) async throws -> PreparedHintScan? {
        try checkpoint(request)
        guard request.configuration.scope == .hints else {
            return nil
        }
        preparedHints = nil
        let application = transport.application(pid: request.pid)
        guard let window = transport.focusedWindow(of: application) else {
            return nil
        }
        let windows = transport.windows(of: application)
        let snapshot = try scan(request)
        try checkpoint(request)
        guard transport.focusedWindow(of: application) == window,
              transport.windows(of: application) == windows, !snapshot.targets.isEmpty
        else {
            return nil
        }
        let candidates = snapshot.targets.compactMap { registeredTargets[$0.id] }
        guard candidates.count == snapshot.targets.count else {
            return nil
        }
        let token = UUID()
        preparedHints = HintPreparation(
            token: token, request: request, window: window, windows: windows,
            candidates: candidates, createdAt: clock.now()
        )
        return PreparedHintScan(token: token, preview: snapshot)
    }

    func refreshHints(_ request: ScanRequest, preparation: UUID) async throws -> ScanSnapshot? {
        try checkpoint(request)
        guard let prepared = preparedHints, prepared.token == preparation,
              prepared.request.pid == request.pid, prepared.request.bundleIdentifier == request.bundleIdentifier,
              prepared.request.configuration == request.configuration, prepared.request.desktop == request.desktop,
              clock.now() < prepared.createdAt.advanced(by: .seconds(30))
        else {
            return nil
        }
        let startedAt = clock.now()
        var state = ScanState<Node>(scanPlan: .screenTargetResolution)
        let application = axCall(state: &state) { transport.application(pid: request.pid) }
        guard axCall(state: &state, { transport.focusedWindow(of: application) }) == prepared.window,
              axCall(state: &state, { transport.windows(of: application) }) == prepared.windows
        else {
            return nil
        }
        for candidate in prepared.candidates {
            try checkpoint(request)
            guard refresh(candidate, request: request, application: application, state: &state) else {
                return nil
            }
        }
        try checkpoint(request)
        guard axCall(state: &state, { transport.focusedWindow(of: application) }) == prepared.window else {
            return nil
        }
        let targets = assignHints(
            to: deduplicate(state.targets, scope: .hints),
            characters: request.configuration.hintCharacters
        )
        retainTargets(targets, nodes: state.targetNodes)
        return ScanSnapshot(
            pid: request.pid, generation: request.generation, targets: targets,
            metrics: ScanMetrics(
                totalDurationNanoseconds: nanoseconds(from: startedAt, to: clock.now()),
                firstUsefulResultNanoseconds: nil, visitedNodes: state.visitedNodes,
                axCalls: state.axCalls, axBatchCalls: state.axBatchCalls,
                axRequestedAttributes: state.axRequestedAttributes, resultCount: targets.count,
                mainThreadAXCalls: state.mainThreadAXCalls
            )
        )
    }

    func discardPreparedHints(_ preparation: UUID) async {
        if preparedHints?.token == preparation {
            preparedHints = nil
        }
    }

    func releaseHintResources() async {
        preparedHints = nil
        registeredTargets.removeAll()
        registrationBatches.removeAll()
        registrationSessions.removeAll()
    }

    private func refresh(
        _ candidate: RegisteredTarget,
        request: ScanRequest,
        application: Node,
        state: inout ScanState<Node>
    )
        -> Bool {
        state.visitedNodes += 1
        guard let current = nodeSnapshot(candidate.node, using: .screenTargetResolution, state: &state),
              !current.isHidden, current.isEnabled, screenIdentityMatches(current, target: candidate.target),
              let frame = current.frame, frame.width > 2, frame.height > 2,
              request.desktop.accessibilityFrames.contains(where: { $0.intersects(frame) }),
              hitMatches(
                  candidate.node,
                  frame: frame,
                  application: application,
                  deadline: request.deadline,
                  recordCall: { state.axCalls += 1 }
              )
        else {
            return false
        }
        let target = TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: request.pid, role: current.role, subrole: current.subrole,
                accessibilityIdentifier: current.accessibilityIdentifier, expectedFrame: frame, menuPath: []
            ),
            kind: .clickable, frame: frame, hint: "", label: current.label, role: current.role,
            breadcrumb: [], shortcut: nil, isTextElement: current.isTextElement
        )
        state.targets.append(target)
        state.targetNodes[target.id] = candidate.node
        return true
    }
}
