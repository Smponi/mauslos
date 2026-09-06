import AppKit
@testable import mouseless
import QuartzCore
import SwiftUI
import XCTest

/// Opt-in audit. Synthetic scan timings exclude cross-process IPC; layout timings exclude GPU/presentation.
/// Enable with TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 when invoking xcodebuild.
final class PerformanceAuditTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testScanAndSearchMeasurements() async throws {
        try requireAudit()
        for count in [300, 1000, 5000] {
            let menu = FixtureAXNode(id: -1, snapshot: AXNodeSnapshot(
                role: "AXMenuBar",
                children: (0..<count).map {
                    FixtureAXNode(id: $0, snapshot: AXNodeSnapshot(role: "AXMenuItem", label: "Command \($0)"))
                }
            ))
            let root = FixtureAXNode(id: -2, snapshot: AXNodeSnapshot(role: "AXApplication"))
            let scanner = AccessibilityScanner(
                transport: FixtureAXTransport(root: root, menuNode: menu), clock: ContinuousScanClock()
            )
            var durations: [Double] = []
            var mapping: [Double] = []
            var indexing: [Double] = []
            var searching: [Double] = []
            var lastSnapshot: ScanSnapshot?
            let worker = ActionSearchWorker()
            for sample in 1...21 {
                let snapshot = try await scanner.scan(request(scope: .actions(
                    includeMenuBar: true, includeSystemMenu: true
                )))
                let mapStart = CACurrentMediaTime()
                let items = ActionScanner.map(snapshot).items
                let mapTime = (CACurrentMediaTime() - mapStart) * 1000
                let indexStart = CACurrentMediaTime()
                await worker.replaceItems(items, dataGeneration: UInt64(sample))
                let indexTime = (CACurrentMediaTime() - indexStart) * 1000
                let searchStart = CACurrentMediaTime()
                let response = await worker.search(ActionSearchRequest(
                    dataGeneration: UInt64(sample), queryGeneration: 1, query: "com"
                ))
                let searchTime = (CACurrentMediaTime() - searchStart) * 1000
                XCTAssertEqual(response?.matches.count, 100)
                if sample > 1 {
                    durations.append(Double(snapshot.metrics.totalDurationNanoseconds) / 1_000_000)
                    mapping.append(mapTime)
                    indexing.append(indexTime)
                    searching.append(searchTime)
                }
                lastSnapshot = snapshot
            }
            report("menu_\(count)_scan", samples: durations)
            report("menu_\(count)_map", samples: mapping)
            report("menu_\(count)_index", samples: indexing)
            report("menu_\(count)_search", samples: searching)
            if let snapshot = lastSnapshot {
                record("menu_\(count) cap=300 results=\(snapshot.targets.count) " +
                    "visited=\(snapshot.metrics.visitedNodes) batches=\(snapshot.metrics.axBatchCalls)")
            }
        }
    }

    @MainActor
    func testTraversalAndIdentityContracts() async throws {
        try requireAudit()
        let offscreen = (1...5000).map {
            FixtureAXNode(id: $0, snapshot: AXNodeSnapshot(
                role: "AXGroup", frame: CGRect(x: 10, y: 5000 + $0, width: 50, height: 30)
            ))
        }
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication", children: offscreen))
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root), clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(request(scope: .hints))
        record("offscreen nodes=5000 visited=\(snapshot.metrics.visitedNodes) " +
            "batches=\(snapshot.metrics.axBatchCalls) results=\(snapshot.targets.count) " +
            "duration_ms=\(Double(snapshot.metrics.totalDurationNanoseconds) / 1_000_000)")

        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let original = FixtureAXNode(id: 6001, snapshot: AXNodeSnapshot(
            role: "AXButton", frame: frame, label: "Open"
        ))
        let replacement = FixtureAXNode(id: 6002, snapshot: original.snapshot)
        let source = AccessibilityScanner(
            transport: FixtureAXTransport(root: original), clock: ContinuousScanClock()
        )
        let sourceSnapshot = try await source.scan(request(scope: .hints))
        let target = try XCTUnwrap(sourceSnapshot.targets.first)
        let resolver = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: replacement), clock: ContinuousScanClock()
        )
        let result = await resolver.perform(TargetOperationRequest(target: target, operation: .press, deadline: nil))
        record("same_label_replacement result=\(result)")

        // Optional red-capable contract check; deliberately no product fix in this audit.
        if ProcessInfo.processInfo.environment["MOUSELESS_AUDIT_ASSERT_CONTRACTS"] == "1" {
            XCTAssertEqual(result, .staleTarget, "A different row with the same label must not inherit the action")
        }
    }

    @MainActor
    func testHintLayoutMeasurements() async throws {
        try requireAudit()
        for count in [50, 150, 300] {
            let elements = makeHints(count: count)
            var mount: [Double] = []
            var update: [Double] = []
            for sample in 0..<21 {
                let times = autoreleasepool {
                    let start = CACurrentMediaTime()
                    let state = AuditLegacyHintOverlayState()
                    state.update(elements: elements, presentation: presentation(selected: nil), containerFrame: desktop)
                    let host = NSHostingView(rootView: AuditLegacyHintOverlayView(state: state))
                    host.frame = desktop
                    host.layoutSubtreeIfNeeded()
                    let mounted = CACurrentMediaTime()
                    state.update(
                        elements: elements,
                        presentation: presentation(selected: elements[0].hint),
                        containerFrame: desktop
                    )
                    host.layoutSubtreeIfNeeded()
                    let updated = CACurrentMediaTime()
                    return ((mounted - start) * 1000, (updated - mounted) * 1000)
                }
                if sample > 0 {
                    mount.append(times.0)
                    update.append(times.1)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            report("hints_\(count)_hosting_mount_layout_cpu", samples: mount)
            report("hints_\(count)_hosting_update_layout_cpu", samples: update)
        }
    }

    @MainActor
    func testNativeHintDrawingMeasurements() async throws {
        try requireAudit()
        for count in [50, 150, 300] {
            let elements = makeHints(count: count)
            var mount: [Double] = []
            var update: [Double] = []
            var raster: [Double] = []
            for sample in 0..<21 {
                let times = try autoreleasepool {
                    let start = CACurrentMediaTime()
                    let view = HintOverlayDrawingView()
                    view.frame = desktop
                    view.update(elements: elements, presentation: presentation(selected: nil), containerFrame: desktop)
                    view.layoutSubtreeIfNeeded()
                    let mounted = CACurrentMediaTime()
                    view.update(
                        elements: elements,
                        presentation: presentation(selected: elements[0].hint),
                        containerFrame: desktop
                    )
                    view.layoutSubtreeIfNeeded()
                    let updated = CACurrentMediaTime()
                    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                    let rasterStart = CACurrentMediaTime()
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let rasterEnd = CACurrentMediaTime()
                    if sample == 1, let directory = ProcessInfo.processInfo.environment["MOUSELESS_AUDIT_IMAGE_DIR"] {
                        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("hints-\(count).png"))
                    }
                    return ((mounted - start) * 1000, (updated - mounted) * 1000, (rasterEnd - rasterStart) * 1000)
                }
                if sample > 0 {
                    mount.append(times.0)
                    update.append(times.1)
                    raster.append(times.2)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            report("hints_\(count)_native_prepare_cpu", samples: mount)
            report("hints_\(count)_native_update_cpu", samples: update)
            report("hints_\(count)_native_full_bitmap_cpu", samples: raster)
        }
    }

    @MainActor
    func testVisibleHintTrace() async throws {
        try requireAudit()
        guard let readyPath = ProcessInfo.processInfo.environment["MOUSELESS_AUDIT_TRACE_READY_PATH"] else {
            throw XCTSkip("Only run explicitly while recording Instruments")
        }
        try String(ProcessInfo.processInfo.processIdentifier).write(
            toFile: readyPath, atomically: true, encoding: .utf8
        )
        for _ in 0..<600 {
            if FileManager.default.fileExists(atPath: readyPath + ".start") {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard FileManager.default.fileExists(atPath: readyPath + ".start") else {
            throw XCTSkip("Instruments recorder did not start")
        }
        let elements = makeHints(count: 300)
        let window = HintOverlayWindow()
        defer { window.dismiss() }
        record("visible_trace screens=\(NSScreen.screens.map { "\($0.frame) maxHz=\($0.maximumFramesPerSecond)" })")
        for index in 0..<180 {
            window.showHints(elements, selectedHint: elements[index % elements.count].hint)
            try await Task.sleep(for: .milliseconds(33))
        }
    }

    @MainActor
    func testMovementCadenceMeasurement() async throws {
        try requireAudit()
        let mouse = MockMouseController()
        let manager = EventTapManager(
            mouseController: mouse, settings: MockSettings(), hintController: MockHintController(),
            gridController: MockGridController(), actionController: ActionModeController()
        )
        manager.movementVectors[0] = CGVector(dx: 1, dy: 0)
        let start = CACurrentMediaTime()
        manager.startTimerIfNeeded()
        try await Task.sleep(for: .seconds(1))
        manager.stopTimer()
        let elapsed = CACurrentMediaTime() - start
        record("movement elapsed_ms=\(elapsed * 1000) calls=\(mouse.moveCallCount) " +
            "effective_hz=\(Double(mouse.moveCallCount) / elapsed)")
    }

    // MARK: - Private

    private var desktop: CGRect {
        CGRect(x: 0, y: 0, width: 1512, height: 982)
    }

    private func requireAudit() throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_PERFORMANCE_AUDIT"] == "1" else {
            throw XCTSkip("Opt-in performance audit; see docs/reviews/2026-09-05-performance-audit.md")
        }
    }

    private func request(scope: AccessibilityScanScope) -> ScanRequest {
        ScanRequest(
            pid: 42, bundleIdentifier: "audit.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [desktop]),
            configuration: AccessibilityScanConfiguration(
                scope: scope, maxDepth: 30, maxResults: 300, hintCharacters: "asdfghjkl",
                electronAccessibilityEnabled: false, experimentalHeuristicsEnabled: false
            ), generation: 1, deadline: nil
        )
    }

    private func makeHints(count: Int) -> [HintableElement] {
        (0..<count).map { index in
            HintableElement(
                frame: CGRect(x: index % 20 * 70, y: index / 20 * 45, width: 55, height: 30),
                hint: "a\(index)", description: "Action \(index)", displayText: nil,
                isTextElement: false, role: "AXButton"
            )
        }
    }

    private func presentation(selected: String?) -> HintOverlayPresentation {
        HintOverlayPresentation(
            typed: "", isContextMenu: false, selectedHint: selected, targetHint: nil,
            isDragging: false, selectedIsTextElement: false, hintLabelScale: 1
        )
    }

    private func report(_ name: String, samples: [Double]) {
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        record("\(name) n=\(samples.count) p50_ms=\(median) p95_ms=\(p95) raw_ms=\(samples)")
    }

    private func record(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "Performance audit"
        attachment.lifetime = .keepAlways
        add(attachment)
        logInfo(.accessibility, "PERF-AUDIT \(text)")
    }
}
