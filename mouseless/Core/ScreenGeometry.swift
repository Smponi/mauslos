import Cocoa
import CoreGraphics

// MARK: - ScreenGeometry

/// Live access to the display arrangement. Pure geometry lives in `DisplayGeometry`; this type only reads `NSScreen`
/// and caches the snapshot until AppKit reports a display change, so per-frame pointer code never touches `NSScreen`.
enum ScreenGeometry {
    // MARK: - Internal

    /// The current arrangement. Rebuilt lazily after `didChangeScreenParametersNotification` (plug, unplug,
    /// resolution, arrangement, clamshell), so the order in which observers of that notification run is irrelevant.
    static var current: DisplayGeometry {
        installObserverIfNeeded()
        if let cached {
            return cached
        }
        let geometry = DisplayGeometry(screens: NSScreen.screens.compactMap { description(of: $0) })
        cached = geometry
        return geometry
    }

    /// The display under the cursor, found in AppKit space where `NSEvent.mouseLocation` lives.
    static func displayUnderCursor(
        _ cursor: AppKitPoint = AppKitPoint(appKit: NSEvent.mouseLocation)
    )
        -> DisplayGeometry.Display? {
        let geometry = current
        return geometry.display(containing: cursor) ?? geometry.nearestDisplay(to: geometry.globalPoint(cursor))
    }

    static func screen(for display: DisplayGeometry.Display) -> NSScreen? {
        NSScreen.screens.first { displayID(of: $0) == display.id }
    }

    /// Global display frames for scan requests.
    static func accessibilityScreenFrames() -> [CGRect] {
        current.globalFrames
    }

    // MARK: AppKit-only consumers (window placement in AppKit space; no global coordinates involved)

    static func primaryScreen() -> NSScreen? {
        NSScreen.screens.first ?? NSScreen.main
    }

    static func activeScreen(cursorLocation: CGPoint = NSEvent.mouseLocation) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(cursorLocation) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func screen(intersecting rect: CGRect) -> NSScreen? {
        NSScreen.screens
            .map { screen in (screen, screen.frame.intersection(rect)) }
            .filter { !$0.1.isNull }
            .max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?
            .0
    }

    // MARK: - Private

    private static var cached: DisplayGeometry?
    private static var observer: NSObjectProtocol?

    private static func installObserverIfNeeded() {
        guard observer == nil else {
            return
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                cached = nil
            }
        }
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func description(of screen: NSScreen) -> DisplayGeometry.ScreenDescription? {
        guard let id = displayID(of: screen) else {
            return nil
        }
        return DisplayGeometry.ScreenDescription(
            id: id,
            appKitFrame: screen.frame,
            backingScaleFactor: screen.backingScaleFactor,
            maximumFramesPerSecond: screen.maximumFramesPerSecond
        )
    }
}
