import SwiftUI
import MenaceCore

// The winter event (15 December to 6 January): falling snow on the home screen and a free hat.

/// Gentle snowfall over the background. Still flakes with Reduce Motion.
struct Snowfall: View {
    var count = 70
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                var rng = SplitMix64(seed: 11)
                for _ in 0..<count {
                    let x0 = Double.random(in: 0...1, using: &rng) * size.width
                    let y0 = Double.random(in: 0...1, using: &rng)
                    let r = Double.random(in: 1.5...4.5, using: &rng)
                    let speed = Double.random(in: 0.025...0.06, using: &rng) * (r / 3)
                    let sway = Double.random(in: 6...18, using: &rng)
                    let phase = Double.random(in: 0...6.28, using: &rng)
                    let y = (y0 + t * speed).truncatingRemainder(dividingBy: 1) * (size.height + 20) - 10
                    let x = x0 + sin(t * 0.8 + phase) * sway
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.55 + r / 12)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The winter hat: a knitted bobble hat, in the gremlin's 200×220 design space.
struct WinterHat: View {
    var body: some View {
        ZStack {
            BobbleShape().fill(Color(hex: 0xE63946))
                .overlay(
                    // Knit stripes.
                    VStack(spacing: 9) {
                        Capsule().fill(.white.opacity(0.9)).frame(height: 5)
                        Capsule().fill(.white.opacity(0.9)).frame(height: 5)
                    }
                    .padding(.horizontal, 6).padding(.top, 8).padding(.bottom, 10)
                    .mask(BobbleShape())
                )
                .frame(width: 92, height: 48)
            Capsule().fill(Color(hex: 0xF4F1EA)).frame(width: 98, height: 16)
                .overlay(HStack(spacing: 6) { ForEach(0..<9, id: \.self) { _ in Capsule().fill(Color(hex: 0xD8D2C4)).frame(width: 3, height: 10) } })
                .offset(y: 22)
            Circle().fill(.white).frame(width: 26, height: 26)
                .overlay(Circle().stroke(Color(hex: 0xE4DED2), lineWidth: 2))
                .offset(y: -30)
        }
        .offset(y: 4)
    }
}

private struct BobbleShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 4, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX - 4, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.minY - 12), control2: CGPoint(x: r.maxX, y: r.minY - 12))
        p.closeSubpath()
        return p
    }
}
