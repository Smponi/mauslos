import AppKit
@testable import mouseless
import XCTest

// Hermetic stand-ins for the live desktop: displays, keyboard focus, app activation, time-outs.
// Gate tests use these; the few that need the real thing live in `ActionPanelFocusIntegrationTests` (opt-in).

// MARK: - HermeticWorkspace

/// A workspace fake whose apps never switch on their own: real activations on the machine running the tests are
/// invisible to it. Conform private fakes to this instead of `WorkspaceApplicationProviding`.
@MainActor
protocol HermeticWorkspace: WorkspaceApplicationProviding {}

extension HermeticWorkspace {
    func observeApplicationActivation(_: @escaping @MainActor () -> Void) -> WorkspaceObservation {
        WorkspaceObservation()
    }
}

// MARK: - ManualActivationWorkspace

/// Workspace fake whose app switches happen only when a test calls `activateAnotherApplication()`.
@MainActor
final class ManualActivationWorkspace: WorkspaceApplicationProviding {
    // MARK: - Lifecycle

    init(frontmost: RunningApplicationSnapshot? = RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.app")) {
        self.frontmost = frontmost
    }

    // MARK: - Internal

    var frontmost: RunningApplicationSnapshot?

    var observerCount: Int {
        handlers.count
    }

    func frontmostApplication() -> RunningApplicationSnapshot? {
        frontmost
    }

    func observeApplicationActivation(_ handler: @escaping @MainActor () -> Void) -> WorkspaceObservation {
        let id = UUID()
        handlers[id] = handler
        return WorkspaceObservation { [weak self] in
            MainActor.assumeIsolated { self?.handlers[id] = nil }
        }
    }

    func activateAnotherApplication() {
        handlers.values.forEach { $0() }
    }

    // MARK: - Private

    private var handlers: [UUID: @MainActor () -> Void] = [:]
}

// MARK: - OrderFrontOnlyPresenter

/// Orders a panel in without asking the window server for key status. The panel's own first responder still
/// receives editing commands and key events sent to the window; only real focus is left out.
struct OrderFrontOnlyPresenter: OverlayPresenting {
    func presentAsKey(_ window: NSWindow) {
        window.orderFront(nil)
    }
}

// MARK: - ActionModeDesktop + fixture

extension ActionModeDesktop {
    /// One MacBook-sized display, no real focus.
    static let fixtureFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)

    static var fixture: ActionModeDesktop {
        ActionModeDesktop(
            screenFrame: { fixtureFrame },
            displays: { DisplayGeometry(appKitFrames: [fixtureFrame]) },
            presenter: OrderFrontOnlyPresenter()
        )
    }
}

// MARK: - Waiting

/// Waits for state another task produces. Returns as soon as `condition` holds; the time-out only turns a hang into
/// a failure and is no timing expectation — never lower it to "speed up" a test.
@MainActor
func waitUntil(
    timeout: Duration = .seconds(30),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
)
    async throws {
    let deadline = ContinuousClock().now.advanced(by: timeout)
    while !condition() {
        guard ContinuousClock().now < deadline else {
            XCTFail("Condition not met within \(timeout) (hang guard)", file: file, line: line)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(1))
    }
}
