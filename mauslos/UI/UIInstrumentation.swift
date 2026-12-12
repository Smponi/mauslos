import AppKit
import os
import SwiftUI

// MARK: - UIInstrumentation

/// Signposts for the menu bar menu and the Settings window (ADR 0012): open → shown (menu: items built →
/// `menuWillOpen`; Settings: → `viewDidAppear`), and section switches.
/// Durations only (Invariant 9). Instruments: os_signpost, subsystem `com.smponi.mauslos`, category `UI`.
enum UIInstrumentation {
    // MARK: - Internal

    enum Surface: String {
        case menu = "Menu Open"
        case settings = "Settings Open"
    }

    struct Interval {
        fileprivate let surface: Surface
        fileprivate let state: OSSignpostIntervalState
        fileprivate let startedAt: UInt64
    }

    static func begin(_ surface: Surface) -> Interval {
        let state: OSSignpostIntervalState =
            switch surface {
            case .menu: signposter.beginInterval("Menu Open")
            case .settings: signposter.beginInterval("Settings Open")
            }
        return Interval(surface: surface, state: state, startedAt: DispatchTime.now().uptimeNanoseconds)
    }

    static func end(_ interval: Interval) {
        switch interval.surface {
        case .menu: signposter.endInterval("Menu Open", interval.state)
        case .settings: signposter.endInterval("Settings Open", interval.state)
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds &- interval.startedAt
        logDebug(.settings, "\(interval.surface.rawValue): first appearance after \(elapsed / 1000) µs")
    }

    static func sectionShown(_ section: SettingsSection) {
        signposter.emitEvent("Settings Section", "\(section.rawValue)")
    }

    // MARK: - Private

    private static let signposter = OSSignposter(subsystem: "com.smponi.mauslos", category: "UI")
}

// MARK: - InstrumentedHostingController

/// Ends an open interval when the view is on screen (`viewDidAppear`), i.e. after the first layout and render pass.
final class InstrumentedHostingController<Content: View>: NSHostingController<Content> {
    var openInterval: UIInstrumentation.Interval?

    override func viewDidAppear() {
        super.viewDidAppear()
        if let openInterval {
            UIInstrumentation.end(openInterval)
            self.openInterval = nil
        }
    }
}
