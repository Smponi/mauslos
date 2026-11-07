import AppKit
@testable import mouseless
import QuartzCore
import SwiftUI
import XCTest

/// Opt-in UI timing: popover and settings first frame, re-render after a setting changes. Offscreen window, so the
/// numbers cover SwiftUI graph + AppKit layout + one CPU render pass, not window-server compositing.
/// Enable with TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1; TEST_RUNNER_MOUSELESS_UI_PERF_OUT=<file> also writes a text
/// summary there.
@MainActor
final class SettingsUIPerformanceTests: XCTestCase {
    // MARK: - Internal

    func testPopoverFirstFrame() throws {
        try requireAudit()
        let layoutOnly = (0..<21).map { _ in
            let start = CACurrentMediaTime()
            let (window, hosting) = host(
                MenuBarView(model: MouselessStatusModel(runtimeState: .running)),
                size: CGSize(width: 320, height: 420)
            )
            hosting.layoutSubtreeIfNeeded()
            let elapsed = (CACurrentMediaTime() - start) * 1000
            window.contentView = nil
            return elapsed
        }
        report("popover_build_layout", samples: Array(layoutOnly.dropFirst()))
        let samples = (0..<21).map { _ in
            measureFirstFrame(size: CGSize(width: 320, height: 420)) {
                MenuBarView(model: MouselessStatusModel(runtimeState: .running))
            }
        }
        report("popover_first_frame", samples: Array(samples.dropFirst()))
    }

    func testSettingsFirstFrame() throws {
        try requireAudit()
        let layoutOnly = (0..<11).map { _ in
            let start = CACurrentMediaTime()
            let (window, hosting) = host(
                makeSettingsContent(section: .general).0,
                size: CGSize(width: 780, height: 580)
            )
            hosting.layoutSubtreeIfNeeded()
            let elapsed = (CACurrentMediaTime() - start) * 1000
            window.contentView = nil
            return elapsed
        }
        report("settings_build_layout", samples: Array(layoutOnly.dropFirst()))
        let samples = (0..<11).map { _ in
            measureFirstFrame(size: CGSize(width: 780, height: 580)) { makeSettingsContent(section: .general).0 }
        }
        report("settings_first_frame", samples: Array(samples.dropFirst()))
    }

    func testSettingsRerenderAfterSliderChange() throws {
        try requireAudit()
        let (content, _, store) = makeSettingsContent(section: .hints)
        let original = store.hintLabelScale
        defer { store.hintLabelScale = original }
        let (window, hosting) = host(content, size: CGSize(width: 780, height: 580))
        defer { window.orderOut(nil) }
        render(hosting)
        var update: [Double] = []
        var total: [Double] = []
        for step in 0..<31 {
            let start = CACurrentMediaTime()
            store.hintLabelScale = 0.6 + Double(step % 12) * 0.05
            hosting.layoutSubtreeIfNeeded()
            update.append((CACurrentMediaTime() - start) * 1000)
            render(hosting)
            total.append((CACurrentMediaTime() - start) * 1000)
        }
        report("settings_change_update_layout", samples: Array(update.dropFirst()))
        report("settings_change_incl_full_cpu_redraw", samples: Array(total.dropFirst()))
    }

    func testSettingsSectionSwitch() throws {
        try requireAudit()
        let (content, navigation, _) = makeSettingsContent(section: .general)
        let (window, hosting) = host(content, size: CGSize(width: 780, height: 580))
        defer { window.orderOut(nil) }
        render(hosting)
        var update: [Double] = []
        var total: [Double] = []
        let order = SettingsSection.allCases
        for step in 0..<(order.count * 3) {
            let start = CACurrentMediaTime()
            navigation.select(order[step % order.count])
            hosting.layoutSubtreeIfNeeded()
            update.append((CACurrentMediaTime() - start) * 1000)
            render(hosting)
            total.append((CACurrentMediaTime() - start) * 1000)
        }
        report("settings_section_switch_update_layout", samples: Array(update.dropFirst(order.count)))
        for (index, section) in order.enumerated() {
            let perSection = stride(from: order.count + index, to: update.count, by: order.count).map { update[$0] }
            report("  switch_to_\(section.rawValue)", samples: perSection)
        }
        report("settings_section_switch_incl_full_cpu_redraw", samples: Array(total.dropFirst(order.count)))
    }

    // MARK: - Private

    private func requireAudit() throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_PERFORMANCE_AUDIT"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 to measure UI timings")
        }
    }

    private func measureFirstFrame(size: CGSize, _ make: () -> some View) -> Double {
        let start = CACurrentMediaTime()
        let (window, hosting) = host(make(), size: size)
        render(hosting)
        let elapsed = (CACurrentMediaTime() - start) * 1000
        window.orderOut(nil)
        window.contentView = nil
        return elapsed
    }

    private func host(_ view: some View, size: CGSize) -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -4000, y: -4000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        return (window, hosting)
    }

    private func render(_ hosting: NSView) {
        hosting.layoutSubtreeIfNeeded()
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }
    }

    private func report(_ name: String, samples: [Double]) {
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        let line = String(
            format: "%@ n=%d p50_ms=%.2f p95_ms=%.2f max_ms=%.2f",
            name,
            samples.count,
            median,
            p95,
            sorted.last ?? 0
        )
        let attachment = XCTAttachment(string: line)
        attachment.name = "UI performance"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let path = ProcessInfo.processInfo.environment["MOUSELESS_UI_PERF_OUT"],
           let data = (line + "\n").data(using: .utf8) {
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            } else {
                FileManager.default.createFile(atPath: path, contents: data)
            }
        }
    }
}
