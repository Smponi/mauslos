import SwiftUI

// MARK: - PointerSettingsPage

/// Pointer speed and acceleration (ADR 0009), with a preview driven by the real `PointerMotionProfile`.
struct PointerSettingsPage: View {
    // MARK: - Internal

    var body: some View {
        @Bindable var store = store
        SettingsPage(.pointer) {
            Section {
                PointerSpeedPreview(profile: PointerMotionProfile(
                    cruiseSpeed: store.pointerSpeed,
                    accelerates: store.pointerAcceleration
                ))

                LabeledContent {
                    Slider(value: $store.pointerSpeed, in: PointerSpeed.range) {
                        Text(SettingID.pointerSpeed.title)
                    } minimumValueLabel: {
                        Text("Slow")
                    } maximumValueLabel: {
                        Text("Fast")
                    }
                    .labelsHidden()
                    .frame(minWidth: 200, maxWidth: 300)
                } label: {
                    Text(SettingID.pointerSpeed.title)
                }
                .setting(.pointerSpeed)
                .accessibilityValue(PointerSpeedPreview.speedText(store.pointerSpeed))

                Toggle(isOn: $store.pointerAcceleration) {
                    Text(SettingID.pointerAcceleration.title)
                    Text(store.pointerAcceleration
                        ? String(localized: "Starts slow for precision and speeds up the longer you hold a key.")
                        : String(localized: "Moves at one constant speed."))
                }
                .setting(.pointerAcceleration)
            } footer: {
                Text("Hold ⇧ while moving for fine control, at a tenth of the speed.")
            }
        }
    }

    // MARK: - Private

    @Environment(SettingsStore.self) private var store
}

// MARK: - PointerSpeedPreview

/// How far the pointer travels while a key is held: marks at ¼, ½ and 1 s on a fixed 3 000-pt track, plus a
/// pointer that replays one second on request. The replay runs only after a click and stops by itself; with Reduce
/// Motion the marks alone tell the story.
struct PointerSpeedPreview: View {
    // MARK: - Internal

    let profile: PointerMotionProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !reduceMotion {
                    Button {
                        replayStart = .now
                    } label: {
                        Label(String(localized: "Preview"), systemImage: "play.fill")
                    }
                    .controlSize(.small)
                    .disabled(replayStart != nil)
                }
            }
            TimelineView(.animation(paused: replayStart == nil)) { context in
                track(elapsed: replayStart.map { context.date.timeIntervalSince($0) })
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
        }
        .padding(.vertical, 4)
        .task(id: replayStart) {
            guard replayStart != nil else {
                return
            }
            try? await Task.sleep(for: .seconds(Self.replayDuration + 0.4))
            replayStart = nil
        }
    }

    static func speedText(_ speed: Double) -> String {
        String(localized: "\(Int(speed.rounded())) points per second")
    }

    // MARK: - Private

    private static let trackLength = 3000.0
    private static let replayDuration = 1.0
    private static let marks: [(time: Double, label: String)] = [
        (0.25, String(localized: "¼ s")),
        (0.5, String(localized: "½ s")),
        (1, String(localized: "1 s")),
    ]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var replayStart: Date?

    private var summary: String {
        let half = Int(profile.distance(afterHolding: 0.5).rounded())
        let second = Int(profile.distance(afterHolding: 1).rounded())
        return String(localized: "Held ½ s: \(half) pt · 1 s: \(second) pt")
    }

    private func track(elapsed: Double?) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 16
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 6)
                    .offset(y: 8)
                Capsule()
                    .fill(.tint.opacity(0.5))
                    .frame(width: position(1, width: width) + 6, height: 6)
                    .offset(y: 8)
                ForEach(Self.marks, id: \.time) { mark in
                    VStack(spacing: 2) {
                        Rectangle().fill(.secondary).frame(width: 1, height: 12)
                        Text(mark.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .offset(x: position(mark.time, width: width), y: 5)
                }
                if let elapsed {
                    Image(systemName: "cursorarrow")
                        .font(.title3)
                        .shadow(radius: 1)
                        .offset(x: position(min(elapsed, Self.replayDuration), width: width), y: -4)
                }
            }
            .padding(.horizontal, 8)
        }
    }

    private func position(_ time: Double, width: CGFloat) -> CGFloat {
        let fraction = min(profile.distance(afterHolding: time) / Self.trackLength, 1)
        return CGFloat(fraction) * width
    }
}
