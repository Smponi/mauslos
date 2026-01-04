import SwiftUI

/// SwiftUI view for VIM mode indicator pill with Liquid Glass styling
struct VIMIndicatorView: View {
    @Bindable var stateObject: VIMIndicatorStateObject

    var body: some View {
        HStack(spacing: 8) {
            // Status indicator dot
            Circle()
                .fill(modeColor)
                .frame(width: 8, height: 8)
                .shadow(color: modeColor.opacity(0.6), radius: 4)

            // Mode label
            Text(modeLabel)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(0.5)

            // Leader sequence preview
            if !stateObject.leaderKeys.isEmpty {
                Text(leaderKeysString)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .foregroundColor(.white.opacity(0.9))
        .background(pillBackground)
        .clipShape(Capsule())
        .overlay(pillBorder)
        .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 5)
        .animation(.easeInOut(duration: 0.15), value: stateObject.mode)
    }

    // MARK: - Computed Properties

    private var modeColor: Color {
        switch stateObject.mode {
        case .insert:
            return .green
        case .normal:
            return .blue
        case .pending:
            return .orange
        }
    }

    private var modeLabel: String {
        switch stateObject.mode {
        case .insert:
            return "INSERT"
        case .normal:
            return "NORMAL"
        case .pending:
            return "LEADER"
        }
    }

    private var leaderKeysString: String {
        stateObject.leaderKeys.map { keyCodeToChar($0) }.joined()
    }

    private var pillBackground: some View {
        ZStack {
            // Native macOS blur material
            VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)

            // Liquid glass gradient overlay
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.15), location: 0),
                    .init(color: .white.opacity(0.05), location: 0.5),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle color tint based on mode
            modeColor.opacity(0.1)
        }
    }

    private var pillBorder: some View {
        Capsule()
            .stroke(
                LinearGradient(
                    colors: [.white.opacity(0.4), .clear, .white.opacity(0.15)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.5
            )
    }

    // MARK: - Helpers

    private func keyCodeToChar(_ code: UInt16) -> String {
        switch code {
        case 0x00: return "a"
        case 0x0B: return "b"
        case 0x08: return "c"
        case 0x02: return "d"
        case 0x0E: return "e"
        case 0x03: return "f"
        case 0x05: return "g"
        case 0x04: return "h"
        case 0x22: return "i"
        case 0x26: return "j"
        case 0x28: return "k"
        case 0x25: return "l"
        case 0x2E: return "m"
        case 0x2D: return "n"
        case 0x1F: return "o"
        case 0x23: return "p"
        case 0x0C: return "q"
        case 0x0F: return "r"
        case 0x01: return "s"
        case 0x11: return "t"
        case 0x20: return "u"
        case 0x09: return "v"
        case 0x0D: return "w"
        case 0x07: return "x"
        case 0x10: return "y"
        case 0x06: return "z"
        case 0x31: return " "
        default: return "?"
        }
    }
}

// MARK: - Preview

#if DEBUG
struct VIMIndicatorView_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 20) {
            VIMIndicatorView(stateObject: {
                let state = VIMIndicatorStateObject()
                state.mode = .insert
                return state
            }())
            VIMIndicatorView(stateObject: {
                let state = VIMIndicatorStateObject()
                state.mode = .normal
                return state
            }())
            VIMIndicatorView(stateObject: {
                let state = VIMIndicatorStateObject()
                state.mode = .pending(.init())
                state.leaderKeys = [0x04]
                return state
            }())
        }
        .padding(40)
        .background(Color.gray.opacity(0.3))
    }
}
#endif
