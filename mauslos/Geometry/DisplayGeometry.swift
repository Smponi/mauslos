import CoreGraphics

// MARK: - DisplayGeometry

/// Immutable snapshot of the display arrangement, in both coordinate spaces. The only place that converts between
/// global and AppKit coordinates. Pure: build it from `NSScreen` data (`ScreenGeometry.current`) or from frame
/// fixtures in tests.
nonisolated struct DisplayGeometry: Equatable, Sendable {
    // MARK: - Lifecycle

    /// `screens` in `NSScreen.screens` order: the first is the primary display (menu bar, AppKit origin).
    init(screens: [ScreenDescription]) {
        guard let primary = screens.first else {
            displays = []
            primaryHeight = 0
            return
        }
        // The primary display's AppKit frame starts at (0, 0); its top edge is global y = 0.
        let primaryHeight = primary.appKitFrame.maxY
        self.primaryHeight = primaryHeight
        displays = screens.map { screen in
            Display(
                id: screen.id,
                frame: GlobalRect(
                    x: screen.appKitFrame.minX,
                    y: primaryHeight - screen.appKitFrame.maxY,
                    width: screen.appKitFrame.width,
                    height: screen.appKitFrame.height
                ),
                appKitFrame: AppKitRect(appKit: screen.appKitFrame),
                backingScaleFactor: screen.backingScaleFactor,
                maximumFramesPerSecond: screen.maximumFramesPerSecond
            )
        }
    }

    /// Fixture convenience: AppKit frames, primary first, ids 1…n.
    init(appKitFrames: [CGRect]) {
        self.init(screens: appKitFrames.enumerated().map { index, frame in
            ScreenDescription(id: CGDirectDisplayID(index + 1), appKitFrame: frame)
        })
    }

    // MARK: - Internal

    /// What `NSScreen` tells us about one display.
    struct ScreenDescription: Equatable, Sendable {
        var id: CGDirectDisplayID
        var appKitFrame: CGRect
        var backingScaleFactor: CGFloat = 2
        var maximumFramesPerSecond = 60
    }

    struct Display: Equatable, Sendable, Identifiable {
        let id: CGDirectDisplayID
        /// Full display bounds, menu bar and notch area included: the cursor may go there, and Grid and hints
        /// target menu bar items.
        let frame: GlobalRect
        let appKitFrame: AppKitRect
        let backingScaleFactor: CGFloat
        let maximumFramesPerSecond: Int
    }

    static let empty = DisplayGeometry(screens: [])

    /// Points a step may land beyond a display edge and still count as reaching the neighbour across it. macOS
    /// arranges displays edge to edge, but scaled modes can leave sub-point seams.
    static let seamTolerance: CGFloat = 2

    let displays: [Display]

    var primary: Display? {
        displays.first
    }

    /// Global display frames in `NSScreen` order — what scan requests clip against.
    var globalFrames: [CGRect] {
        displays.map(\.frame.cgRect)
    }

    /// Union of all displays (includes the empty corners of L-shaped arrangements).
    var desktopFrame: GlobalRect? {
        guard let first = displays.first else {
            return nil
        }
        return GlobalRect(global: displays.dropFirst().reduce(first.frame.cgRect) { $0.union($1.frame.cgRect) })
    }

    // MARK: Conversion

    func globalPoint(_ point: AppKitPoint) -> GlobalPoint {
        GlobalPoint(x: point.x, y: primaryHeight - point.y)
    }

    func appKitPoint(_ point: GlobalPoint) -> AppKitPoint {
        AppKitPoint(x: point.x, y: primaryHeight - point.y)
    }

    func globalRect(_ rect: AppKitRect) -> GlobalRect {
        let frame = rect.cgRect
        return GlobalRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    func appKitRect(_ rect: GlobalRect) -> AppKitRect {
        let frame = rect.cgRect
        return AppKitRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    // MARK: Lookup

    func display(withID id: CGDirectDisplayID) -> Display? {
        displays.first { $0.id == id }
    }

    func display(containing point: GlobalPoint) -> Display? {
        displays.first { $0.frame.contains(point) }
    }

    func display(containing point: AppKitPoint) -> Display? {
        display(containing: globalPoint(point))
    }

    /// The display a point belongs to, or the closest one when it is off every display.
    func nearestDisplay(to point: GlobalPoint) -> Display? {
        display(containing: point) ?? displays.min {
            $0.frame.clamp(point).distanceSquared(to: point) < $1.frame.clamp(point).distanceSquared(to: point)
        }
    }

    // MARK: Pointer rules

    /// An absolute target (hint, Grid cell, Action item) moved onto the nearest display.
    func clamp(_ point: GlobalPoint) -> GlobalPoint {
        nearestDisplay(to: point)?.frame.clamp(point) ?? point
    }

    /// One relative pointer step, with the rules of a hardware mouse: a step that lands on a display stays there
    /// (crossing shared edges and corners); a step into the void slides along the edge of the display it started
    /// on instead of jumping to whichever display happens to be nearest.
    func step(from origin: GlobalPoint, by delta: CGVector) -> GlobalPoint {
        let target = origin.offset(by: delta)
        guard !displays.isEmpty, display(containing: target) == nil else {
            return target
        }
        let home = nearestDisplay(to: origin)
        let tolerance = Self.seamTolerance
        if let neighbour = displays.first(where: { candidate in
            candidate.id != home?.id && candidate.frame.cgRect.insetBy(dx: -tolerance, dy: -tolerance)
                .contains(target.cgPoint)
        }) {
            return neighbour.frame.clamp(target)
        }
        return home?.frame.clamp(target) ?? target
    }

    // MARK: Overlays

    /// Rects (global) that touch `display`, expressed in its local top-left space. `margin` keeps decorations that
    /// overhang a target (badges, glows) when the target itself ends just beyond the edge.
    func localRects(
        _ rects: [GlobalRect],
        on display: Display,
        margin: CGFloat = 0
    )
        -> [(index: Int, rect: CGRect)] {
        let area = display.frame.cgRect.insetBy(dx: -margin, dy: -margin)
        return rects.enumerated().compactMap { index, rect in
            rect.cgRect.intersects(area) ? (index, display.frame.localRect(of: rect)) : nil
        }
    }

    // MARK: - Private

    /// AppKit height of the primary display; flips y between the spaces.
    private let primaryHeight: CGFloat
}
