import ApplicationServices
@testable import mouseless
import XCTest

/// Opt-in, permission-gated harness for native, Electron, and Xcode workloads.
/// It records real scan metrics without CI timing thresholds.
final class AccessibilityRealWorkloadHarnessTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testExplicitPIDRealWorkload() async throws {
        guard let rawPID = ProcessInfo.processInfo.environment["MOUSELESS_AX_PERF_PID"],
              let pid = pid_t(rawPID)
        else {
            throw XCTSkip("Set MOUSELESS_AX_PERF_PID to an explicit target process")
        }
        guard AXIsProcessTrusted() else {
            throw XCTSkip("Grant Accessibility permission to the test host")
        }

        let scanner = AccessibilityScanner(
            transport: SystemAccessibilityTransport(),
            clock: ContinuousScanClock()
        )
        let desktop = DesktopSnapshot(accessibilityFrames: ScreenGeometry.accessibilityScreenFrames())
        let scope = try XCTUnwrap(
            requestedScope,
            "MOUSELESS_AX_PERF_SCOPE must be hints, actions, actions-no-menu, or scroll"
        )
        var samples: [ScanMetrics] = []
        for generation in 1...5 {
            let request = ScanRequest(
                pid: pid,
                bundleIdentifier: nil,
                desktop: desktop,
                configuration: AccessibilityScanConfiguration(
                    scope: scope,
                    maxDepth: scope == .scrollAreas ? 25 : 30,
                    maxResults: scope == .scrollAreas ? 50 : 300,
                    hintCharacters: "asdfghjkl",
                    electronAccessibilityEnabled: true,
                    experimentalHeuristicsEnabled: false
                ),
                generation: UInt64(generation),
                deadline: ContinuousClock().now.advanced(by: .seconds(10))
            )
            let metrics = try await scanner.scan(request).metrics
            samples.append(metrics)
        }

        XCTAssertTrue(samples.allSatisfy { $0.mainThreadAXCalls == 0 })
        let report = samples
            .enumerated()
            .map { index, metrics in
                "sample=\(index + 1) duration_ns=\(metrics.totalDurationNanoseconds) " +
                    "first_ns=\(metrics.firstUsefulResultNanoseconds ?? 0) visited=\(metrics.visitedNodes) " +
                    "ax_calls=\(metrics.axCalls) batch_calls=\(metrics.axBatchCalls) " +
                    "requested_attributes=\(metrics.axRequestedAttributes) results=\(metrics.resultCount)"
            }
            .joined(separator: "\n")
        let attachment = XCTAttachment(string: report)
        attachment.name = "Accessibility real-workload metrics"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Private

    private var requestedScope: AccessibilityScanScope? {
        switch ProcessInfo.processInfo.environment["MOUSELESS_AX_PERF_SCOPE"] ?? "hints" {
        case "hints": .hints
        case "actions": .actions(includeMenuBar: true, includeSystemMenu: false)
        case "actions-no-menu": .actions(includeMenuBar: false, includeSystemMenu: false)
        case "scroll": .scrollAreas
        default: nil
        }
    }
}
