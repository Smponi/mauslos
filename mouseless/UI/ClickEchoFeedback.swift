//
//  ClickEchoFeedback.swift
//  mouseless
//
//  The end of a Grid pick: the chosen cell folds into the click point, and a ring stays for the system double-click
//  interval with "␣ Double-click" and a draining bar — the window in which Space clicks again.
//

import AppKit
import QuartzCore

// MARK: - ClickEchoPresenting

protocol ClickEchoPresenting: AnyObject {
    /// The cell folds into `point`. `next` is the click count Space would post now (2, 3), nil when there is no echo.
    func present(from cell: GlobalRect, to point: GlobalPoint, next: Int?, interval: CFTimeInterval)
    /// Space clicked again; `next` as above.
    func advance(next: Int?, interval: CFTimeInterval)
    func dismiss()
}

// MARK: - ClickEchoFeedback

final class ClickEchoFeedback: ClickEchoPresenting {
    // MARK: - Lifecycle

    init(geometry: @escaping () -> DisplayGeometry = { ScreenGeometry.current }) {
        self.geometry = geometry
    }

    // MARK: - Internal

    func present(from cell: GlobalRect, to point: GlobalPoint, next: Int?, interval: CFTimeInterval) {
        let area = Self.area(around: cell, point: point)
        let window = window ?? Self.makeWindow()
        self.window = window
        window.setFrame(geometry().appKitRect(area).cgRect, display: false)
        let view = window.echoView
        view.frame = NSRect(origin: .zero, size: area.cgRect.size)
        let local = area.localRect(of: GlobalRect(x: point.x, y: point.y, width: 0, height: 0)).origin
        let cellRect = area.localRect(of: cell)
        view.play(from: cellRect, to: local, next: next, interval: interval, reduceMotion: reduceMotion)
        window.orderFrontRegardless()
        scheduleHide(after: next == nil ? 0.3 : interval)
    }

    func advance(next: Int?, interval: CFTimeInterval) {
        guard let window, window.isVisible else {
            return
        }
        window.echoView.advance(next: next, interval: interval, reduceMotion: reduceMotion)
        scheduleHide(after: next == nil ? 0.3 : interval)
    }

    func dismiss() {
        hideTask?.cancel()
        hideTask = nil
        window?.orderOut(nil)
    }

    // MARK: - Private

    private let geometry: () -> DisplayGeometry
    private var window: EchoWindow?
    private var hideTask: Task<Void, Never>?

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The cell, the ring and the tag to its lower right, with room for shadows.
    private static func area(around cell: GlobalRect, point: GlobalPoint) -> GlobalRect {
        let ring = CGRect(x: point.x - 24, y: point.y - 24, width: 48 + 170, height: 48 + 30)
        let union = cell.cgRect.union(ring).insetBy(dx: -16, dy: -16).integral
        return GlobalRect(global: union)
    }

    private static func makeWindow() -> EchoWindow {
        let window = EchoWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.contentView = window.echoView
        return window
    }

    private func scheduleHide(after delay: CFTimeInterval) {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000) + 60))
            guard !Task.isCancelled else {
                return
            }
            self?.window?.orderOut(nil)
        }
    }
}

// MARK: - EchoWindow

private final class EchoWindow: NSWindow {
    let echoView = ClickEchoView()
}

// MARK: - ClickEchoView

/// Layers only: a morphing ring and a tag image with a draining bar. Nothing redraws per frame on the CPU.
private final class ClickEchoView: NSView {
    // MARK: - Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for layer in [ring, rim] {
            layer.fillColor = nil
            self.layer?.addSublayer(layer)
        }
        ring.strokeColor = NSColor.systemOrange.cgColor
        ring.lineWidth = 1.5
        rim.strokeColor = NSColor.black.withAlphaComponent(0.35).cgColor
        rim.lineWidth = 1
        layer?.addSublayer(tagLayer)
        tagLayer.addSublayer(bar)
        bar.backgroundColor = NSColor.systemOrange.cgColor
        bar.anchorPoint = CGPoint(x: 0, y: 0.5)
        bar.cornerRadius = 1
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    // MARK: - Internal

    override var isFlipped: Bool {
        true
    }

    func play(from cell: CGRect, to point: CGPoint, next: Int?, interval: CFTimeInterval, reduceMotion: Bool) {
        self.point = point
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let circle = Self.circlePath(at: point, radius: 17)
        let rimCircle = Self.circlePath(at: point, radius: 18.25)
        for layer in [ring, rim, tagLayer] {
            layer.removeAllAnimations()
            layer.opacity = 1
            layer.transform = CATransform3DIdentity
        }
        // Layers span the view with their anchor on the click point, so the countdown shrinks toward it.
        for layer in [ring, rim] {
            layer.bounds = CGRect(origin: .zero, size: bounds.size)
            layer.anchorPoint = CGPoint(x: point.x / max(1, bounds.width), y: point.y / max(1, bounds.height))
            layer.position = point
            layer.contentsScale = window?.backingScaleFactor ?? 2
        }
        ring.path = circle
        rim.path = rimCircle
        CATransaction.commit()

        if !reduceMotion {
            let fold = CABasicAnimation(keyPath: "path")
            fold.fromValue = CGPath(roundedRect: cell, cornerWidth: 4, cornerHeight: 4, transform: nil)
            fold.toValue = circle
            fold.duration = 0.15
            fold.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            ring.add(fold, forKey: "fold")
            let rimFold = fold.copy() as? CABasicAnimation
            rimFold?.fromValue = CGPath(
                roundedRect: cell.insetBy(dx: -1, dy: -1),
                cornerWidth: 5,
                cornerHeight: 5,
                transform: nil
            )
            rimFold?.toValue = rimCircle
            rimFold.map { rim.add($0, forKey: "fold") }
        }
        countDown(next: next, interval: interval, delay: reduceMotion ? 0 : 0.15, reduceMotion: reduceMotion)
    }

    func advance(next: Int?, interval: CFTimeInterval, reduceMotion: Bool) {
        countDown(next: next, interval: interval, delay: 0, reduceMotion: reduceMotion)
    }

    // MARK: - Private

    private let ring = CAShapeLayer()
    private let rim = CAShapeLayer()
    private let tagLayer = CALayer()
    private let bar = CALayer()
    private var point = CGPoint.zero

    private static func circlePath(at center: CGPoint, radius: CGFloat) -> CGPath {
        // A rounded rect with full radius: same element structure as the cell's rounded rect, so the fold morphs.
        CGPath(
            roundedRect: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
    }

    /// The ring fades and the bar drains over the interval: the visible window for the next Space.
    private func countDown(next: Int?, interval: CFTimeInterval, delay: CFTimeInterval, reduceMotion: Bool) {
        let begin = CACurrentMediaTime() + delay
        guard let next else {
            tagLayer.isHidden = true
            fade([ring, rim], duration: 0.25, begin: begin)
            return
        }
        renderTag(next: next)
        tagLayer.isHidden = false
        let drain = CABasicAnimation(keyPath: "bounds.size.width")
        drain.fromValue = tagLayer.bounds.width - 16
        drain.toValue = 0
        drain.duration = interval
        drain.beginTime = begin
        drain.fillMode = .both
        drain.isRemovedOnCompletion = false
        bar.add(drain, forKey: "drain")
        fade([ring, rim], duration: interval, begin: begin)
        guard !reduceMotion else {
            return
        }
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.55
        shrink.duration = interval
        shrink.beginTime = begin
        shrink.fillMode = .both
        shrink.isRemovedOnCompletion = false
        for layer in [ring, rim] {
            layer.add(shrink, forKey: "shrink")
        }
    }

    private func fade(_ layers: [CALayer], duration: CFTimeInterval, begin: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        fade.beginTime = begin
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        for layer in layers {
            layer.add(fade, forKey: "fade")
        }
    }

    /// "␣ Double-click" on graphite, at the ring's lower right; the bar runs along its bottom edge.
    private func renderTag(next: Int) {
        let title = next >= 3 ? String(localized: "Triple-click") : String(localized: "Double-click")
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ])
        let key = NSAttributedString(string: "␣", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        let size = CGSize(width: ceil(text.size().width) + 4 + 20 + 5 + 8, height: 22)
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor(white: 0.11, alpha: 0.9).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            let cap = NSRect(x: 4, y: 3, width: 20, height: 16)
            NSColor.white.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4).fill()
            key.draw(at: NSPoint(x: cap.midX - key.size().width / 2, y: cap.midY - key.size().height / 2))
            text.draw(at: NSPoint(x: cap.maxX + 5, y: rect.midY - text.size().height / 2))
            return true
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tagLayer.contents = image
        tagLayer.contentsScale = window?.backingScaleFactor ?? 2
        tagLayer.frame = CGRect(origin: CGPoint(x: point.x + 22, y: point.y + 12), size: size)
        bar.removeAllAnimations()
        bar.frame = CGRect(x: 8, y: size.height - 3, width: size.width - 16, height: 2)
        CATransaction.commit()
    }
}
