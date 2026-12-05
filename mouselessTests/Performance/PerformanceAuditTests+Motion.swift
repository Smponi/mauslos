import AppKit
@testable import mouseless
import XCTest

// MARK: - PerformanceAuditTests + Motion

/// Opt-in (`TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1`): real display links, real wall clock. Nothing is posted — the
/// mouse is a recording fake. Results go to the test attachments and `PERF-AUDIT` log lines.
extension PerformanceAuditTests {
    /// Frames per second, distance per second and idle wakeups of the motion clock on every attached display.
    @MainActor
    func testMotionClockMeasurement() async throws {
        try requireAudit()
        for screen in NSScreen.screens {
            for accelerates in [false, true] {
                try await measureMotion(on: screen, accelerates: accelerates)
            }
        }
    }

    /// Cost of distributing 300 hints over one vs. two per-display windows (renderer unchanged; Paket 03).
    @MainActor
    func testPerDisplayHintOverlayMeasurement() async throws {
        try requireAudit()
        let elements = makeHints(count: 300)
        let arrangements: [(String, DisplayGeometry)] = [
            ("1_display", DisplayGeometry(appKitFrames: [DisplayArrangement.primary])),
            ("2_displays", DisplayArrangement.all[1].geometry),
        ]
        for (name, geometry) in arrangements {
            let overlay = HintOverlay { geometry }
            defer { overlay.dismiss() }
            var samples: [Double] = []
            for sample in 0..<21 {
                let start = CACurrentMediaTime()
                overlay.showHints(elements, selectedHint: elements[sample % elements.count].hint, present: false)
                let duration = (CACurrentMediaTime() - start) * 1000
                if sample > 0 {
                    samples.append(duration)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            report("hints_300_per_display_update_\(name)", samples: samples)
        }
    }

    // MARK: - Private

    @MainActor
    private func measureMotion(on screen: NSScreen, accelerates: Bool) async throws {
        let settings = MockSettings()
        settings.pointerAcceleration = accelerates
        let mouse = MockMouseController()
        let driver = DisplayLinkFrameDriver()
        let geometry = ScreenGeometry.current
        let display = try XCTUnwrap(geometry.displays.first { $0.id == screen.displayID })
        mouse.currentPosition = display.frame.center
        // One huge display: the measurement must not stop at an edge.
        let unbounded = DisplayGeometry(screens: [
            DisplayGeometry.ScreenDescription(
                id: display.id, appKitFrame: CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
            ),
        ])
        let geometryProvider: () -> DisplayGeometry = { unbounded }
        let manager = EventTapManager(
            mouseController: mouse, settings: settings, hintController: MockHintController(),
            gridController: MockGridController(), actionController: TestActionModeController(),
            scrollController: TestScrollModeController(), frameDriver: driver,
            displayGeometry: geometryProvider
        )
        var ticks: [FrameTick] = []
        manager.movementVectors[0] = CGVector(dx: 1, dy: 0)
        manager.startMotionIfNeeded()
        let forward = driver.onFrame
        driver.onFrame = { tick in
            ticks.append(tick)
            forward?(tick)
        }
        try await Task.sleep(for: .seconds(1))
        manager.movementVectors.removeAll()
        manager.stopMotion()
        let framesAtStop = ticks.count
        try await Task.sleep(for: .milliseconds(500))

        guard let first = ticks.first, let last = ticks.last, ticks.count > 1 else {
            record("motion display=\(display.id) no frames")
            return
        }
        let span = last.targetTimestamp - first.targetTimestamp
        let distance = mouse.moveByCalledWith.reduce(0) { $0 + $1.dx }
        let modelled = PointerMotionProfile(cruiseSpeed: settings.pointerSpeed, accelerates: accelerates)
            .distance(afterHolding: last.targetTimestamp - first.timestamp)
        let intervals = zip(ticks.dropFirst(), ticks).map { ($0.targetTimestamp - $1.targetTimestamp) * 1000 }
        record(
            "motion display=\(display.id) max_hz=\(screen.maximumFramesPerSecond) accel=\(accelerates) " +
                "frames=\(ticks.count) fps=\(Double(ticks.count - 1) / span) " +
                "interval_ms_max=\(intervals.max() ?? 0) distance_pt=\(distance) model_pt=\(modelled) " +
                "idle_frames_after_stop=\(ticks.count - framesAtStop) link_running=\(driver.isRunning)"
        )
    }
}
