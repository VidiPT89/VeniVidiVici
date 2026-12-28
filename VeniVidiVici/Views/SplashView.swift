import SwiftUI

/// The short introduction shown when the app opens.
struct SplashView: View {
    let onFinish: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false

    private static let duration = 4.2

    private let cast: [(Species, Double, Double)] = [
        (.robot, 0.54, 0.08),
        (.cat, 0.07, 0.93),
        (.wizard, 0.72, 0.12),
        (.alien, 0.38, 0.88),
        (.ghost, 0.60, 0.45),
    ]

    var body: some View {
        ZStack {
            PixelBackdrop(density: 110, intensity: 1.3)
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: finish)

            if reduceMotion {
                content(elapsed: Self.duration)
            } else {
                TimelineView(.animation) { timeline in
                    content(elapsed: timeline.date.timeIntervalSince(start))
                }
            }
        }
        .task {
            start = Date()
            try? await Task.sleep(for: .seconds(reduceMotion ? 2.6 : Self.duration))
            finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    private func content(elapsed: Double) -> some View {
        GeometryReader { proxy in
            let pixel = max(5, min(10, floor(proxy.size.width / 96)))
            VStack(spacing: 0) {
                Spacer(minLength: 20)

                HStack(alignment: .bottom, spacing: pixel * 2.2) {
                    ForEach(Array(cast.enumerated()), id: \.offset) { index, member in
                        let arrival = ease((elapsed - 0.9 - Double(index) * 0.16) / 0.5)
                        PixelAvatar(
                            species: member.0,
                            hue: member.1,
                            accentHue: member.2,
                            mood: elapsed > 2.3 && elapsed < 3.4 ? .happy : .idle,
                            size: pixel * 9.6
                        )
                        .offset(y: (1 - arrival) * -70)
                        .opacity(min(1, arrival * 1.6))
                    }
                }
                .allowsHitTesting(false)
                .padding(.bottom, pixel * 3.4)

                HStack(spacing: pixel * 3) {
                    PixelWord(word: "VENI", color: Theme.gold, pixel: pixel, progress: phase(elapsed, from: 0.25, over: 0.6))
                    PixelWord(word: "VIDI", color: Theme.pink, pixel: pixel, progress: phase(elapsed, from: 0.75, over: 0.6))
                    PixelWord(word: "VICI", color: Theme.mint, pixel: pixel, progress: phase(elapsed, from: 1.25, over: 0.6))
                }
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("VeniVidiVici")

                Text(settings.t("Your squad of specialised agents", "O teu esquadrão de agentes especializados"))
                    .font(Theme.body(17, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, pixel * 2.6)
                    .opacity(phase(elapsed, from: 1.9, over: 0.5))
                    .offset(y: (1 - phase(elapsed, from: 1.9, over: 0.5)) * 8)

                loadingBar(progress: phase(elapsed, from: 0.3, over: Self.duration - 0.7), pixel: pixel)
                    .padding(.top, pixel * 3)

                Spacer(minLength: 20)

                credits
                    .opacity(phase(elapsed, from: 0.5, over: 0.6))
                    .padding(.bottom, 30)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var credits: some View {
        VStack(spacing: 9) {
            Text("Developed by \(Credits.developer)")
                .font(Theme.body(13.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            HStack(spacing: 18) {
                CreditLink(label: Credits.siteLabel, symbol: "globe", url: Credits.site)
                CreditLink(label: Credits.githubLabel, symbol: "chevron.left.forwardslash.chevron.right", url: Credits.github)
            }
        }
    }

    private func loadingBar(progress: Double, pixel: CGFloat) -> some View {
        let segments = 18
        let lit = Int((progress * Double(segments)).rounded(.down))
        return HStack(spacing: 3) {
            ForEach(0..<segments, id: \.self) { index in
                Rectangle()
                    .fill(index < lit ? Theme.accent : Theme.border)
                    .frame(width: pixel * 1.1, height: pixel * 1.1)
            }
        }
        .accessibilityHidden(true)
    }

    private func phase(_ elapsed: Double, from begin: Double, over length: Double) -> Double {
        min(1, max(0, (elapsed - begin) / length))
    }

    /// Ease out with a small bounce at the end.
    private func ease(_ value: Double) -> Double {
        let x = min(1, max(0, value))
        let overshoot = 1.70158
        return 1 + (overshoot + 1) * pow(x - 1, 3) + overshoot * pow(x - 1, 2)
    }
}

struct CreditLink: View {
    let label: String
    let symbol: String
    let url: URL
    @State private var hovering = false

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .bold))
                Text(label).font(Theme.label(11.5))
            }
            .foregroundStyle(hovering ? Theme.accent : Theme.muted)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
