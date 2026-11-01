import CoreGraphics

// Two coordinate spaces describe the same desktop (docs/engineering/coordinate-systems.md):
//
// - Global: Quartz Event Services, Core Graphics display APIs and Accessibility. Origin at the top-left of the
//   primary display, y grows down. Everything Mouseless posts, warps, clamps or hit-tests lives here.
// - AppKit: `NSScreen.frame`, `NSWindow.frame`, `NSEvent.mouseLocation`. Origin at the bottom-left of the primary
//   display, y grows up.
//
// Both use points and share x, so a `CGPoint` from one is silently accepted by APIs of the other — the bug class of
// Paket 03. These wrappers make the space part of the type. Raw values enter through labelled initializers that
// name the source's contract (`global:` / `appKit:`); converting between the spaces exists only in
// `DisplayGeometry`, which knows the primary display.

// MARK: - GlobalPoint

/// A point in the global (top-left origin) display space.
nonisolated struct GlobalPoint: Hashable, Sendable {
    // MARK: - Lifecycle

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    /// Wraps a value from an API that reports global coordinates: `CGEvent.location`, AX positions and frames.
    init(global point: CGPoint) {
        self.init(x: point.x, y: point.y)
    }

    // MARK: - Internal

    var x: CGFloat
    var y: CGFloat

    /// For APIs that take global coordinates as `CGPoint` (`CGEvent(mouseEventSource:…)`, `CGWarpMouseCursorPosition`).
    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }

    func offset(by delta: CGVector) -> GlobalPoint {
        GlobalPoint(x: x + delta.dx, y: y + delta.dy)
    }

    func distanceSquared(to other: GlobalPoint) -> CGFloat {
        let dx = x - other.x
        let dy = y - other.y
        return dx * dx + dy * dy
    }
}

// MARK: - GlobalRect

/// A rectangle in the global (top-left origin) display space. `minY` is its top edge.
nonisolated struct GlobalRect: Hashable, Sendable {
    // MARK: - Lifecycle

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        cgRect = CGRect(x: x, y: y, width: width, height: height)
    }

    /// Wraps a value from an API that reports global coordinates: AX frames, `CGDisplayBounds`.
    init(global rect: CGRect) {
        cgRect = rect
    }

    // MARK: - Internal

    /// For APIs and drawing code that take global coordinates as `CGRect`.
    let cgRect: CGRect

    var origin: GlobalPoint {
        GlobalPoint(global: cgRect.origin)
    }

    var center: GlobalPoint {
        GlobalPoint(x: cgRect.midX, y: cgRect.midY)
    }

    var width: CGFloat {
        cgRect.width
    }

    var height: CGFloat {
        cgRect.height
    }

    /// Half-open like a display's pixel grid: the right and bottom edges belong to the neighbour.
    func contains(_ point: GlobalPoint) -> Bool {
        point.x >= cgRect.minX && point.x < cgRect.maxX && point.y >= cgRect.minY && point.y < cgRect.maxY
    }

    func intersects(_ other: GlobalRect) -> Bool {
        cgRect.intersects(other.cgRect)
    }

    /// Nearest point inside the rect. The far edges are excluded (`maxX − 1`), so the cursor's hot spot stays on a
    /// pixel of this display instead of landing on the shared edge of a neighbour.
    func clamp(_ point: GlobalPoint) -> GlobalPoint {
        GlobalPoint(
            x: max(cgRect.minX, min(point.x, cgRect.maxX - 1)),
            y: max(cgRect.minY, min(point.y, cgRect.maxY - 1))
        )
    }

    /// `rect` relative to this rect's top-left corner — the local space of a flipped view filling it.
    func localRect(of rect: GlobalRect) -> CGRect {
        rect.cgRect.offsetBy(dx: -cgRect.minX, dy: -cgRect.minY)
    }

    /// The global point of a local, top-left-origin position inside this rect.
    func globalPoint(atLocal local: CGPoint) -> GlobalPoint {
        GlobalPoint(x: cgRect.minX + local.x, y: cgRect.minY + local.y)
    }
}

// MARK: - AppKitPoint

/// A point in AppKit's (bottom-left origin) screen space.
nonisolated struct AppKitPoint: Hashable, Sendable {
    // MARK: - Lifecycle

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    /// Wraps a value from an AppKit API: `NSEvent.mouseLocation`, window or screen origins.
    init(appKit point: CGPoint) {
        self.init(x: point.x, y: point.y)
    }

    // MARK: - Internal

    var x: CGFloat
    var y: CGFloat

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

// MARK: - AppKitRect

/// A rectangle in AppKit's (bottom-left origin) screen space. `minY` is its bottom edge.
nonisolated struct AppKitRect: Hashable, Sendable {
    // MARK: - Lifecycle

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        cgRect = CGRect(x: x, y: y, width: width, height: height)
    }

    /// Wraps a value from an AppKit API: `NSScreen.frame`, `NSWindow.frame`.
    init(appKit rect: CGRect) {
        cgRect = rect
    }

    // MARK: - Internal

    /// For `NSWindow.setFrame` and other AppKit APIs.
    let cgRect: CGRect

    func contains(_ point: AppKitPoint) -> Bool {
        cgRect.contains(point.cgPoint)
    }
}
