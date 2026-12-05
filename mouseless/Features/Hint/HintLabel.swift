import SwiftUI

// MARK: - HintLabel

struct HintLabel: View {
    // MARK: - Internal

    let hint: String
    let typed: String
    var isSelected = false
    var isTarget = false
    var isDragSource = false
    var scale: CGFloat = 1.0

    var body: some View {
        HStack(spacing: 0) {
            Text(typed.uppercased())
                .foregroundColor(isHighlighted ? .black.opacity(0.5) : .white.opacity(0.5))

            Text(String(hint.dropFirst(typed.count)).uppercased())
                .foregroundColor(isHighlighted ? .black : .white)
        }
        .font(.system(size: fontSize, weight: .bold, design: .monospaced))
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background(backgroundColor)
        .cornerRadius(cornerRadius)
        .shadow(color: .black.opacity(isHighlighted ? 0.5 : 0.3), radius: isHighlighted ? 8 : 3)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(isHighlighted ? 0.8 : 0), lineWidth: 2)
        )
        .overlay(
            // Drag indicator icon for source
            Group {
                if isDragSource {
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 10 * scale))
                        .foregroundColor(.white)
                        .offset(x: 20 * scale, y: -10 * scale)
                }
            }
        )
        .scaleEffect(isHighlighted ? 1.1 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHighlighted)
    }

    // MARK: - Private

    private var fontSize: CGFloat {
        (isHighlighted ? 14 : 12) * scale
    }

    private var hPadding: CGFloat {
        (isHighlighted ? 8 : 5) * scale
    }

    private var vPadding: CGFloat {
        (isHighlighted ? 5 : 3) * scale
    }

    private var cornerRadius: CGFloat {
        (isHighlighted ? 6 : 4) * scale
    }

    private var backgroundColor: Color {
        if isDragSource {
            Color.orange // Drag source = orange
        } else if isTarget {
            Color.green // Drag target = green
        } else if isSelected {
            Color.cyan // Selected (action mode) = cyan
        } else {
            Color.orange // Default
        }
    }

    private var isHighlighted: Bool {
        isSelected || isTarget || isDragSource
    }
}
