import CoreGraphics
import Dispatch
import Foundation

/// Deep Accessibility module. Its custom serial executor keeps blocking AX IPC off
/// the MainActor and off Swift's cooperative global executor.
actor AccessibilityScanner<Transport: AccessibilityTransport, Clock: AccessibilityScanClock>: AccessibilityAccessing {
    // MARK: - Lifecycle

    init(transport: Transport, clock: Clock) {
        executor = DispatchSerialQueue(
            label: "com.phil.mouseless.accessibility",
            qos: .userInitiated
        )
        self.transport = transport
        self.clock = clock
    }

    init(transport: Transport, clock: Clock, executor: DispatchSerialQueue) {
        self.executor = executor
        self.transport = transport
        self.clock = clock
    }

    // MARK: - Internal

    typealias Node = Transport.Node

    struct ScanState<Node: Hashable> {
        let scanPlan: AXAttributePlan
        var publish: (@Sendable (ScanSnapshot) -> Void)?
        var startedAt = ContinuousClock().now
        var lastPublishedAt = ContinuousClock().now
        var lastPublishedCount = 0
        var streamHints: [UUID: String] = [:]
        let registrationSession = UUID()
        var targets: [TargetSnapshot] = []
        var targetNodes: [UUID: Node] = [:]
        var visitedNodes = 0
        var axCalls = 0
        var axBatchCalls = 0
        var axRequestedAttributes = 0
        var mainThreadAXCalls = 0
        var firstResultAt: ContinuousClock.Instant?
        var traversedNodes: Set<Node> = []
        var snapshots: [SnapshotCacheKey<Node>: AXNodeSnapshot<Node>] = [:]
        var actions: [Node: Set<String>] = [:]
    }

    struct SnapshotCacheKey<Node: Hashable>: Hashable {
        let node: Node
        let plan: AXAttributePlan
    }

    struct BrowserProcessIdentity: Hashable {
        let pid: pid_t
        let bundleIdentifier: String?
    }

    nonisolated let executor: DispatchSerialQueue
    let transport: Transport
    let clock: Clock
    var browserAccessibilityAttempts: Set<BrowserProcessIdentity> = []
    var registeredTargets: [UUID: RegisteredTarget] = [:]
    var registrationBatches: [UUID] = []
    var registrationSessions: [UUID: Set<UUID>] = [:]
    var preparedHints: HintPreparation?

    let alwaysClickableRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXTextField", "AXMenuButton", "AXSlider", "AXMenuItem", "AXTabButton",
        "AXOutlineRow", "AXTreeItem", "AXListItem", "AXTab", "AXTabGroup",
        "AXDisclosureTriangle", "AXComboBox", "AXIncrementor", "AXColorWell",
    ]
    let ignoredRoles: Set = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler", "AXValueIndicator",
        "AXMatte", "AXLayoutArea", "AXLayoutItem",
    ]
    let stopRecursionRoles: Set = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXTextField", "AXMenuButton", "AXSlider", "AXTextArea",
    ]
    let scrollableRoles: Set = [
        "AXScrollArea", "AXList", "AXOutline", "AXTable", "AXTextArea",
    ]
    let scrollActions: Set = [
        "AXScrollUpByPage", "AXScrollDownByPage", "AXScrollLeftByPage", "AXScrollRightByPage",
    ]
    let clickableActions: Set = [
        "AXPress", "AXShowMenu", "AXPick", "AXConfirm", "AXOpen", "AXCancel",
        "AXRaise", "AXShowAlternateUI",
    ]

    let clickableDOMPatterns = [
        "btn", "button", "click", "link", "tab", "action", "tappable", "interactive",
        "selectable", "pressable", "toggle", "expand", "collapse", "menu-item", "nav-item",
        "list-item", "tree-item", "is-active", "is-clickable",
    ]

    // MARK: - Actor Executor

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    // MARK: - AccessibilityScanning

    func scan(_ request: ScanRequest) throws -> ScanSnapshot {
        try runScan(request)
    }

    func runScan(_ request: ScanRequest, publish: (@Sendable (ScanSnapshot) -> Void)? = nil) throws -> ScanSnapshot {
        AccessibilityScanInstrumentation.begin()
        var completedMetrics: ScanMetrics?
        defer {
            if let completedMetrics {
                AccessibilityScanInstrumentation.complete(completedMetrics)
            } else if Task.isCancelled {
                AccessibilityScanInstrumentation.cancelled()
            } else {
                AccessibilityScanInstrumentation.failed()
            }
        }
        let startedAt = clock.now()
        var state = ScanState<Node>(scanPlan: .scan(request.configuration), publish: publish, startedAt: startedAt)
        try checkpoint(request)

        let application = axCall(state: &state) {
            transport.application(pid: request.pid)
        }
        try scanApplication(application, request: request, state: &state)

        let targets = publish == nil ? assignHints(
            to: deduplicate(state.targets, scope: request.configuration.scope),
            characters: request.configuration.hintCharacters
        ) : streamTargets(request, state: &state)
        retainTargets(targets, nodes: state.targetNodes, session: state.registrationSession)
        let finishedAt = clock.now()
        let metrics = ScanMetrics(
            totalDurationNanoseconds: nanoseconds(from: startedAt, to: finishedAt),
            firstUsefulResultNanoseconds: state.firstResultAt.map { nanoseconds(from: startedAt, to: $0) },
            visitedNodes: state.visitedNodes,
            axCalls: state.axCalls,
            axBatchCalls: state.axBatchCalls,
            axRequestedAttributes: state.axRequestedAttributes,
            resultCount: targets.count,
            mainThreadAXCalls: state.mainThreadAXCalls
        )
        completedMetrics = metrics
        return ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: targets,
            metrics: metrics
        )
    }

    // MARK: - AccessibilityTargetPerforming

    func perform(_ request: TargetOperationRequest) -> TargetOperationResult {
        guard !Task.isCancelled, !isExpired(request.deadline) else {
            return .staleTarget
        }
        let application = transport.application(pid: request.target.identity.pid)
        let resolved: (node: Node, frame: CGRect?)? =
            if request.target.identity.menuPath.isEmpty {
                resolveScreenTarget(request.target, in: application, deadline: request.deadline)
            } else {
                resolveMenuTarget(request.target, in: application).map { ($0, nil) }
            }
        guard let resolved, !Task.isCancelled, !isExpired(request.deadline) else {
            return .staleTarget
        }

        switch request.operation {
        case .validate:
            guard let frame = resolved.frame else {
                return .unsupported
            }
            return .valid(frame: frame)
        case .press,
             .showMenu:
            return transport.perform(request.operation, on: resolved.node) ? .performed : .unsupported
        }
    }

    // MARK: - AccessibilityFocusReading

    func focusedRole(for pid: pid_t) -> String? {
        guard !Task.isCancelled,
              let focused = transport.focusedElement(of: transport.application(pid: pid))
        else {
            return nil
        }
        guard !Task.isCancelled else {
            return nil
        }
        return transport.snapshot(of: focused, using: .focus)?.role
    }

    func checkpoint(_ request: ScanRequest) throws {
        if Task.isCancelled {
            throw AccessibilityScanError.cancelled
        }
        if isExpired(request.deadline) {
            throw AccessibilityScanError.deadlineExceeded
        }
    }

    func isExpired(_ deadline: ContinuousClock.Instant?) -> Bool {
        guard let deadline else {
            return false
        }
        return clock.now() >= deadline
    }

    func axCall<Result>(
        state: inout ScanState<Node>,
        isBatch: Bool = false,
        _ operation: () -> Result
    )
        -> Result {
        state.axCalls += 1
        if isBatch {
            state.axBatchCalls += 1
        }
        if Thread.isMainThread {
            state.mainThreadAXCalls += 1
        }
        return operation()
    }

    func nanoseconds(
        from start: ContinuousClock.Instant,
        to end: ContinuousClock.Instant
    )
        -> UInt64 {
        let components = start.duration(to: end).components
        let seconds = UInt64(max(0, components.seconds))
        let attoseconds = UInt64(max(0, components.attoseconds))
        return seconds * 1_000_000_000 + attoseconds / 1_000_000_000
    }

    // MARK: - Private

    private func scanApplication(
        _ application: Node,
        request: ScanRequest,
        state: inout ScanState<Node>
    )
        throws {
        let processIdentity = BrowserProcessIdentity(
            pid: request.pid,
            bundleIdentifier: request.bundleIdentifier
        )
        if request.configuration.electronAccessibilityEnabled,
           browserAccessibilityAttempts.insert(processIdentity).inserted {
            let callCount = axCall(state: &state) {
                transport.enableBrowserAccessibility(for: application)
            }
            state.axCalls += max(0, callCount - 1)
            if Thread.isMainThread {
                state.mainThreadAXCalls += max(0, callCount - 1)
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
                isWebContent: false,
                state: &state
            )
        }

        if case let .actions(includeMenuBar, includeSystemMenu) = request.configuration.scope,
           includeMenuBar,
           let menuBar = axCall(state: &state, { transport.menuBar(of: application) }) {
            try scanMenu(
                node: menuBar,
                request: request,
                breadcrumb: [],
                isAppleMenu: false,
                includeSystemMenu: includeSystemMenu,
                state: &state
            )
        }
    }
}
