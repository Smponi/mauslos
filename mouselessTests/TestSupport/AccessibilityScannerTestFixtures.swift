import CoreGraphics
import Dispatch
import Foundation
@testable import mouseless
import Synchronization

// MARK: - FixtureAXNode

final class FixtureAXNode: Hashable, Sendable {
    // MARK: - Lifecycle

    init(id: Int, snapshot: AXNodeSnapshot<FixtureAXNode>) {
        self.id = id
        self.snapshot = snapshot
    }

    // MARK: - Internal

    let id: Int
    let snapshot: AXNodeSnapshot<FixtureAXNode>

    static func == (lhs: FixtureAXNode, rhs: FixtureAXNode) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - BlockingAXGate

final class BlockingAXGate: Sendable {
    // MARK: - Internal

    func waitUntilStarted() async {
        await withCheckedContinuation { continuation in
            let resumeImmediately = state.withLock { state in
                if state.started {
                    return true
                }
                state.waiter = continuation
                return false
            }
            if resumeImmediately {
                continuation.resume()
            }
        }
    }

    func block() {
        let waiter = state.withLock { state in
            state.started = true
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume()
        release.wait()
    }

    func unblock() {
        release.signal()
    }

    // MARK: - Private

    private struct State {
        var started = false
        var waiter: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())
    private let release = DispatchSemaphore(value: 0)
}

// MARK: - AXAttributePlanRecorder

final class AXAttributePlanRecorder: Sendable {
    // MARK: - Internal

    var recordedPlans: [AXAttributePlan] {
        state.withLock { $0.plans }
    }

    var mainThreadAXCalls: Int {
        state.withLock { $0.mainThreadAXCalls }
    }

    var applicationPIDs: [pid_t] {
        state.withLock { $0.applicationPIDs }
    }

    func recordAXCall(plan: AXAttributePlan? = nil) {
        state.withLock { state in
            if let plan {
                state.plans.append(plan)
            }
            if Thread.isMainThread {
                state.mainThreadAXCalls += 1
            }
        }
    }

    func recordApplication(pid: pid_t) {
        state.withLock { state in
            state.applicationPIDs.append(pid)
            if Thread.isMainThread {
                state.mainThreadAXCalls += 1
            }
        }
    }

    func reset() {
        state.withLock { $0 = State() }
    }

    // MARK: - Private

    private struct State {
        var plans: [AXAttributePlan] = []
        var applicationPIDs: [pid_t] = []
        var mainThreadAXCalls = 0
    }

    private let state = Mutex(State())
}

// MARK: - FixtureAXTransport

struct FixtureAXTransport: AccessibilityTransport {
    // MARK: - Lifecycle

    init(
        root: FixtureAXNode,
        blockedNodeID: Int? = nil,
        blockingGate: BlockingAXGate? = nil,
        hitNode: FixtureAXNode? = nil,
        menuNode: FixtureAXNode? = nil,
        focusedNode: FixtureAXNode? = nil,
        planRecorder: AXAttributePlanRecorder? = nil
    ) {
        self.root = root
        self.blockedNodeID = blockedNodeID
        self.blockingGate = blockingGate
        self.hitNode = hitNode
        self.menuNode = menuNode
        self.focusedNode = focusedNode
        self.planRecorder = planRecorder
        var pending = [root]
        var candidates: [FixtureAXNode] = []
        while let node = pending.popLast() {
            if node.snapshot.frame != nil {
                candidates.append(node)
            }
            pending.append(contentsOf: node.snapshot.children)
        }
        hitCandidates = candidates
    }

    // MARK: - Internal

    let root: FixtureAXNode
    var blockedNodeID: Int?
    var blockingGate: BlockingAXGate?
    var hitNode: FixtureAXNode?
    var menuNode: FixtureAXNode?
    var focusedNode: FixtureAXNode?
    var planRecorder: AXAttributePlanRecorder?

    func application(pid: pid_t) -> FixtureAXNode {
        planRecorder?.recordApplication(pid: pid)
        return root
    }

    func systemWide() -> FixtureAXNode {
        planRecorder?.recordAXCall()
        return root
    }

    func focusedElement(of _: FixtureAXNode) -> FixtureAXNode? {
        planRecorder?.recordAXCall()
        return focusedNode
    }

    func enableBrowserAccessibility(for _: FixtureAXNode) -> Int {
        planRecorder?.recordAXCall()
        return 0
    }

    func windows(of _: FixtureAXNode) -> [FixtureAXNode] {
        planRecorder?.recordAXCall()
        return []
    }

    func focusedWindow(of _: FixtureAXNode) -> FixtureAXNode? {
        root
    }

    func snapshot(of node: FixtureAXNode, using plan: AXAttributePlan) -> AXNodeSnapshot<FixtureAXNode>? {
        planRecorder?.recordAXCall(plan: plan)
        if node.id == blockedNodeID {
            blockingGate?.block()
        }
        return node.snapshot
    }

    func actions(of node: FixtureAXNode) -> Set<String> {
        planRecorder?.recordAXCall()
        return node.snapshot.actions
    }

    func menuBar(of _: FixtureAXNode) -> FixtureAXNode? {
        planRecorder?.recordAXCall()
        return menuNode
    }

    func element(at point: CGPoint, in _: FixtureAXNode) -> FixtureAXNode? {
        planRecorder?.recordAXCall()
        if let hitNode {
            return hitNode
        }
        return hitCandidates.first { $0.snapshot.frame?.contains(point) == true }
    }

    func parent(of _: FixtureAXNode) -> FixtureAXNode? {
        planRecorder?.recordAXCall()
        return nil
    }

    func perform(_: TargetOperation, on _: FixtureAXNode) -> Bool {
        planRecorder?.recordAXCall()
        return true
    }

    // MARK: - Private

    private let hitCandidates: [FixtureAXNode]
}
