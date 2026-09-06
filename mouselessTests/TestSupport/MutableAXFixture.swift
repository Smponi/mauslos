import CoreGraphics
import Foundation
@testable import mouseless
import Synchronization

// MARK: - MutableAXFixture

final class MutableAXFixture: Sendable {
    // MARK: - Lifecycle

    init(_ snapshots: [Int: AXNodeSnapshot<Int>]) {
        state = Mutex(State(snapshots: snapshots))
    }

    // MARK: - Internal

    struct State {
        var snapshots: [Int: AXNodeSnapshot<Int>]
        var focusedWindow: Int? = 0
        var windows = [0]
        var hitOverride: Int?
        var performed: [TargetOperation] = []
        var parents: [Int: Int] = [:]
    }

    func mutate(_ operation: (inout State) -> Void) {
        state.withLock(operation)
    }

    func read<Result>(_ operation: (State) -> Result) -> Result {
        state.withLock { operation($0) }
    }

    // MARK: - Private

    private let state: Mutex<State>
}

// MARK: - MutableAXTransport

struct MutableAXTransport: AccessibilityTransport {
    let fixture: MutableAXFixture

    func application(pid _: pid_t) -> Int {
        0
    }

    func systemWide() -> Int {
        0
    }

    func focusedElement(of _: Int) -> Int? {
        nil
    }

    func enableBrowserAccessibility(for _: Int) -> Int {
        0
    }

    func windows(of _: Int) -> [Int] {
        fixture.read(\.windows)
    }

    func focusedWindow(of _: Int) -> Int? {
        fixture.read(\.focusedWindow)
    }

    func snapshot(of node: Int, using _: AXAttributePlan) -> AXNodeSnapshot<Int>? {
        fixture.read { $0.snapshots[node] }
    }

    func actions(of node: Int) -> Set<String> {
        fixture.read { $0.snapshots[node]?.actions ?? [] }
    }

    func menuBar(of _: Int) -> Int? {
        nil
    }

    func element(at point: CGPoint, in _: Int) -> Int? {
        fixture.read { state in
            if let hitOverride = state.hitOverride {
                return hitOverride
            }
            return state.snapshots.first { $0.key != 0 && $0.value.frame?.contains(point) == true }?.key
        }
    }

    func parent(of node: Int) -> Int? {
        fixture.read { $0.parents[node] }
    }

    func perform(_ operation: TargetOperation, on _: Int) -> Bool {
        fixture.mutate { $0.performed.append(operation) }
        return true
    }
}
