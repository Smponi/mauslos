//
//  OnboardingWindow.swift
//  mouseless
//
//  Created by Smponi on 30.12.25.
//

import Cocoa
import SwiftUI

// MARK: - OnboardingWindow

/// Setup guide window. Owns permission polling for exactly as long as it is visible.
final class OnboardingWindow: NSWindow, NSWindowDelegate {
    // MARK: - Lifecycle

    init(
        permissionFlow: PermissionFlow,
        initialStep: OnboardingStep,
        onFinish: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.permissionFlow = permissionFlow
        model = OnboardingModel(step: initialStep)
        self.onFinish = onFinish
        self.onClose = onClose
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        title = String(localized: "Welcome to Mouseless")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace]
        delegate = self
        let rootView = OnboardingView(model: model, permissionFlow: permissionFlow) { [weak self] in
            self?.finish()
        }
        contentView = NSHostingView(rootView: rootView)
        center()
    }

    // MARK: - Internal

    static let contentSize = CGSize(width: 680, height: 580)

    func show(step: OnboardingStep) {
        model.step = step
        permissionFlow.startPolling()
        makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_: Notification) {
        permissionFlow.stopPolling()
        guard !didFinish else {
            return
        }
        // Closing after Mouseless already runs counts as done; otherwise the guide returns on next launch.
        if permissionFlow.stage == .ready {
            UserSettings.shared.onboardingCompleted = true
        }
        onClose()
    }

    // MARK: - Private

    private let permissionFlow: PermissionFlow
    private let model: OnboardingModel
    private let onFinish: () -> Void
    private let onClose: () -> Void
    private var didFinish = false

    private func finish() {
        didFinish = true
        onFinish()
        close()
    }
}
