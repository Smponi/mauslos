import CoreGraphics
import Dispatch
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
        plans.withLock { $0 }
    }

    func record(_ plan: AXAttributePlan) {
        plans.withLock { $0.append(plan) }
    }

    func reset() {
        plans.withLock { $0.removeAll() }
    }

    // MARK: - Private

    private let plans = Mutex<[AXAttributePlan]>([])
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
    }

    // MARK: - Internal

    let root: FixtureAXNode
    var blockedNodeID: Int?
    var blockingGate: BlockingAXGate?
    var hitNode: FixtureAXNode?
    var menuNode: FixtureAXNode?
    var focusedNode: FixtureAXNode?
    var planRecorder: AXAttributePlanRecorder?

    func application(pid _: pid_t) -> FixtureAXNode {
        root
    }

    func systemWide() -> FixtureAXNode {
        root
    }

    func focusedElement(of _: FixtureAXNode) -> FixtureAXNode? {
        focusedNode
    }

    func enableBrowserAccessibility(for _: FixtureAXNode) -> Int {
        0
    }

    func windows(of _: FixtureAXNode) -> [FixtureAXNode] {
        []
    }

    func snapshot(of node: FixtureAXNode, using plan: AXAttributePlan) -> AXNodeSnapshot<FixtureAXNode>? {
        planRecorder?.record(plan)
        if node.id == blockedNodeID {
            blockingGate?.block()
        }
        return node.snapshot
    }

    func actions(of node: FixtureAXNode) -> Set<String> {
        node.snapshot.actions
    }

    func menuBar(of _: FixtureAXNode) -> FixtureAXNode? {
        menuNode
    }

    func element(at _: CGPoint, in _: FixtureAXNode) -> FixtureAXNode? {
        hitNode
    }

    func parent(of _: FixtureAXNode) -> FixtureAXNode? {
        nil
    }

    func perform(_: TargetOperation, on _: FixtureAXNode) -> Bool {
        true
    }
}
