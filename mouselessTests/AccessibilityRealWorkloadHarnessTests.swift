import ApplicationServices
@testable import mouseless
import XCTest

/// Opt-in, permission-gated harness for native, Electron, and Xcode workloads.
/// It records real scan metrics without CI timing thresholds.
final class AccessibilityRealWorkloadHarnessTests: XCTestCase {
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
        var samples: [ScanMetrics] = []
        for generation in 1...5 {
            let request = ScanRequest(
                pid: pid,
                bundleIdentifier: nil,
                desktop: desktop,
                configuration: AccessibilityScanConfiguration(
                    scope: .hints,
                    maxDepth: 30,
                    maxResults: 300,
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
}
