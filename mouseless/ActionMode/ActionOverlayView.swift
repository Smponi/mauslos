import AppKit
import SwiftUI

// MARK: - ActionOverlayView

struct ActionOverlayView: View {
    // MARK: - Internal

    @Bindable var controller: ActionModeController

    var body: some View {
        VStack(spacing: 0) {
            searchField
            divider
            contentArea
            footerHints
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DarkLiquidGlassBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(glassStroke)
        .shadow(color: .black.opacity(0.5), radius: 40, x: 0, y: 20)
        .scaleEffect(isAppearing ? 1.0 : 0.95)
        .opacity(isAppearing ? 1.0 : 0.0)
        .onAppear {
            // Defer animation to avoid layout recursion during initial layout pass
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    isAppearing = true
                }
            }
        }
    }

    // MARK: - Private

    @State private var isAppearing = false

    @State private var cursorBlink = true
    @State private var cursorTask: Task<Void, Never>?

    // MARK: - Footer Hints

    private var footerHints: some View {
        HStack(spacing: 16) {
            keyboardHint(key: "↩", label: "Select")
            keyboardHint(key: "⇧↩", label: "Right-click")
            keyboardHint(key: "↑↓", label: "Navigate")
            keyboardHint(key: "esc", label: "Cancel")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.15))
    }

    // MARK: - Search Field (display only - keyboard handled by EventTapManager)

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.white.opacity(0.4))
                .font(.system(size: 15, weight: .medium))

            // Query text with cursor
            HStack(spacing: 0) {
                if controller.query.isEmpty {
                    // Cursor before placeholder
                    Rectangle()
                        .fill(Color.white.opacity(0.7))
                        .frame(width: 2, height: 20)
                        .opacity(cursorBlink ? 1 : 0)

                    Text("Search actions...")
                        .font(.system(size: 17, weight: .regular, design: .default))
                        .foregroundColor(.white.opacity(0.4))
                } else {
                    // Typed text with cursor after
                    Text(controller.query)
                        .font(.system(size: 17, weight: .regular, design: .default))
                        .foregroundColor(.white)

                    Rectangle()
                        .fill(Color.white.opacity(0.7))
                        .frame(width: 2, height: 20)
                        .opacity(cursorBlink ? 1 : 0)
                }

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .onAppear { startCursorBlink() }
        .onDisappear { stopCursorBlink() }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
    }

    // MARK: - Content Area

    @ViewBuilder private var contentArea: some View {
        if controller.isLoading {
            loadingView
        } else if controller.filteredItems.isEmpty {
            emptyView
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        let items = controller.filteredItems
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, match in
                        ActionRowView(
                            match: match,
                            isSelected: index == controller.selectedIndex
                        )
                        .id(match.id)
                        .onTapGesture {
                            controller.selectedIndex = index
                            controller.executeSelected()
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .onChange(of: controller.selectedIndex) { _, newIndex in
                guard newIndex >= 0, newIndex < items.count else {
                    return
                }
                withAnimation(.easeOut(duration: 0.08)) {
                    proxy.scrollTo(items[newIndex].id, anchor: .center)
                }
            }
        }
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .scaleEffect(0.9)
                .tint(.white.opacity(0.6))
            Text("Scanning actions...")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundColor(.white.opacity(0.2))
            Text("No matching actions")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Glass Styling

    private var glassStroke: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(
                LinearGradient(
                    colors: [.white.opacity(0.25), .white.opacity(0.05), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.5
            )
    }

    private func keyboardHint(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.5))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 3))
            Text(label)
                .font(.system(size: 9, weight: .regular))
                .foregroundColor(.white.opacity(0.35))
        }
    }

    private func startCursorBlink() {
        cursorTask?.cancel()
        cursorTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled {
                    cursorBlink.toggle()
                }
            }
        }
    }

    private func stopCursorBlink() {
        cursorTask?.cancel()
        cursorTask = nil
    }
}

// MARK: - ActionRowView

struct ActionRowView: View {
    // MARK: - Internal

    let match: FuzzyMatch
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            sourceIcon
            contentStack
            Spacer()
            badgeStack
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isSelected ? Color.white.opacity(0.1) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 6)
    }

    // MARK: - Private

    private var sourceIcon: some View {
        Group {
            switch match.item.source {
            case .menu:
                Image(systemName: "menubar.rectangle")
            case .hint:
                // Show hint code as badge-style
                Text(match.item.title)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.cyan.opacity(0.9))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundColor(.white.opacity(0.35))
        .frame(width: 28, alignment: .center)
    }

    private var contentStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            // For hints: show description with highlighting; for menu: show title with highlighting
            if match.item.source == .hint {
                highlightedDescription
            } else {
                highlightedTitle
            }

            // Subtitle: breadcrumb for menus - styled path
            if !match.item.breadcrumb.isEmpty {
                breadcrumbView
            }
        }
    }

    private var breadcrumbView: some View {
        HStack(spacing: 3) {
            ForEach(Array(match.item.breadcrumb.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Text("›")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundColor(.white.opacity(0.2))
                }
                Text(item)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(.white.opacity(0.35))
            }
        }
        .lineLimit(1)
    }

    private var highlightedDescription: some View {
        let desc = match.item.displayText ?? match.item.description ?? "UI Element"
        let isTextEl = match.item.isTextElement

        if isTextEl && !match.matchedDescriptionIndices.isEmpty {
            // Text element: character highlighting with subtle background
            var result = AttributedString(desc)
            result.foregroundColor = .white.opacity(0.85)
            result.font = .system(size: 13, weight: .regular)

            for index in match.matchedDescriptionIndices {
                guard index >= 0, index < desc.count else {
                    continue
                }
                let stringIndex = desc.index(desc.startIndex, offsetBy: index)
                let nextIndex = desc.index(after: stringIndex)
                let range = stringIndex..<nextIndex
                if let attrRange = Range(range, in: result) {
                    result[attrRange].foregroundColor = .cyan
                    result[attrRange].font = .system(size: 13, weight: .bold)
                    result[attrRange].backgroundColor = .cyan.opacity(0.15)
                }
            }
            return AnyView(Text(result).lineLimit(1))
        } else {
            // Icon/non-text element: description + frame indicator
            var result = AttributedString(desc)
            result.foregroundColor = .white.opacity(0.85)
            result.font = .system(size: 13, weight: .regular)

            // Still highlight matched chars if any
            for index in match.matchedDescriptionIndices {
                guard index >= 0, index < desc.count else { continue }
                let stringIndex = desc.index(desc.startIndex, offsetBy: index)
                let nextIndex = desc.index(after: stringIndex)
                let range = stringIndex..<nextIndex
                if let attrRange = Range(range, in: result) {
                    result[attrRange].foregroundColor = .cyan
                    result[attrRange].font = .system(size: 13, weight: .semibold)
                }
            }

            return AnyView(
                HStack(spacing: 4) {
                    Text(result)
                    if !isTextEl {
                        Image(systemName: "rectangle.dashed")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.3))
                    }
                }
                .lineLimit(1)
            )
        }
    }

    private var highlightedTitle: some View {
        let title = match.item.title
        var result = AttributedString(title)
        result.foregroundColor = .white.opacity(0.85)
        result.font = .system(size: 13, weight: .regular)

        for index in match.matchedIndices {
            guard index >= 0, index < title.count else {
                continue
            }
            let stringIndex = title.index(title.startIndex, offsetBy: index)
            let nextIndex = title.index(after: stringIndex)
            let range = stringIndex..<nextIndex
            if let attrRange = Range(range, in: result) {
                result[attrRange].foregroundColor = .cyan
                result[attrRange].font = .system(size: 13, weight: .semibold)
            }
        }

        return Text(result)
            .lineLimit(1)
    }

    @ViewBuilder private var badgeStack: some View {
        HStack(spacing: 6) {
            // Keyboard shortcut for menu items
            if let shortcut = match.item.shortcut {
                Text(shortcut)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.4))
            }

            // Source badge
            if match.item.source == .menu {
                Text("MENU")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(.white.opacity(0.25))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06))
                    .clipShape(Capsule())
            } else {
                Text("HINT")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(.cyan.opacity(0.4))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.cyan.opacity(0.08))
                    .clipShape(Capsule())
            }
        }
    }
}

// MARK: - DarkLiquidGlassBackground

struct DarkLiquidGlassBackground: View {
    var body: some View {
        ZStack {
            // Lighter blur material
            ActionVisualEffectView(material: .popover, blendingMode: .behindWindow)

            // Subtle dark tint
            Color.black.opacity(0.25)

            // Subtle top highlight
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.06), location: 0),
                    .init(color: .clear, location: 0.4),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

// MARK: - ActionVisualEffectView

struct ActionVisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context _: Context) {
        // Only update if changed to avoid layout recursion
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
    }
}
