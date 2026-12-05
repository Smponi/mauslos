import Cocoa
import SwiftUI

// MARK: - UserFeedback

/// Short, non-modal notice for empty or failed mode activations.
struct UserFeedback: Equatable {
    let symbolName: String
    let title: String
    let detail: String?

    var announcement: String {
        [title, detail].compactMap(\.self).joined(separator: ". ")
    }
}

// MARK: - UserFeedbackPresenting

@MainActor
protocol UserFeedbackPresenting: AnyObject {
    func present(_ feedback: UserFeedback)
    func dismiss()
}

// MARK: - FeedbackHUD

/// Small glass HUD near the bottom of the active screen. Never takes focus, ignores the mouse,
/// announces itself to VoiceOver, and drops the slide-in when Reduce Motion is on.
@MainActor
final class FeedbackHUD: UserFeedbackPresenting {
    // MARK: - Internal

    static let shared = FeedbackHUD()

    var displayDuration: Duration = .seconds(2.5)

    func present(_ feedback: UserFeedback) {
        present(feedback, duration: displayDuration)
    }

    /// Longer notices (e.g. the one-time activation change) stay up for `duration`.
    func present(_ feedback: UserFeedback, duration: Duration) {
        guard let screen = ScreenGeometry.activeScreen() ?? ScreenGeometry.primaryScreen() else {
            logWarn(.hintMode, "Feedback HUD skipped: no screen available")
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: FeedbackHUDView(feedback: feedback))
        panel.contentView = hosting
        let size = hosting.fittingSize
        let finalFrame = NSRect(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.minY + 96,
            width: size.width,
            height: size.height
        )

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reduceMotion ? finalFrame : finalFrame.offsetBy(dx: 0, dy: -12), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.12 : 0.22
            panel.animator().alphaValue = 1
            if !reduceMotion {
                panel.animator().setFrame(finalFrame, display: true)
            }
        }

        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: feedback.announcement,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
        logInfo(.hintMode, "Feedback: \(feedback.title)")

        presentationID &+= 1
        let currentID = presentationID
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else {
                return
            }
            await self?.fadeOut(presentationID: currentID)
        }
    }

    func dismiss() {
        presentationID &+= 1
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
    }

    // MARK: - Private

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var presentationID: UInt64 = 0

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }

    private func fadeOut(presentationID expectedID: UInt64) async {
        guard let panel, presentationID == expectedID else {
            return
        }
        await NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }
        // A newer notice may have replaced this one during the fade.
        guard presentationID == expectedID else {
            return
        }
        panel.orderOut(nil)
    }
}

// MARK: - FeedbackHUDView

private struct FeedbackHUDView: View {
    let feedback: UserFeedback

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: feedback.symbolName)
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feedback.title)
                    .font(.headline)
                if let detail = feedback.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .padding(8)
        .fixedSize()
    }
}
