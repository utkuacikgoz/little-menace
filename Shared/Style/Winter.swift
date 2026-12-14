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

/// A soft bank of snow along the bottom of the screen.
struct SnowDrift: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .top) {
                DriftShape().fill(Color.white)
                DriftShape().fill(Color(hex: 0xDCEBFA)).offset(y: 22)
            }
            .frame(height: 150)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DriftShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + 40))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY + 30),
                   control1: CGPoint(x: r.width * 0.18, y: r.minY), control2: CGPoint(x: r.width * 0.32, y: r.minY + 52))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + 18),
                   control1: CGPoint(x: r.width * 0.68, y: r.minY + 8), control2: CGPoint(x: r.width * 0.86, y: r.minY + 44))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Frost creeping in from the top corners.
struct FrostCorners: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: .topLeading, startRadius: 0, endRadius: 190)
            RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: .topTrailing, startRadius: 0, endRadius: 190)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The Snow Day sky: icy blue by day, deep winter blue at night, whatever theme is worn.
struct SnowDaySky: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LinearGradient(colors: scheme == .dark ? [Color(hex: 0x14284D), Color(hex: 0x2C4C80)] : [Color(hex: 0x8FC6F2), Color(hex: 0xD9EEFF)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// A snowball the gremlin threw at the screen, stuck to the glass.
struct SnowSplat: View {
    var body: some View {
        ZStack {
            ForEach(0..<9, id: \.self) { i in
                let a = Double(i) / 9 * 2 * .pi + 0.4
                let d = Double(38 + (i * 13) % 26)
                Circle().fill(.white)
                    .frame(width: CGFloat(14 + (i * 7) % 16), height: CGFloat(14 + (i * 7) % 16))
                    .offset(x: cos(a) * d, y: sin(a) * d)
            }
            Capsule().fill(.white).frame(width: 14, height: 46).offset(x: -18, y: 58)
            Capsule().fill(.white).frame(width: 10, height: 34).offset(x: 20, y: 52)
            Circle().fill(.white).frame(width: 96, height: 96)
            Circle().fill(Color(hex: 0xDCEBFA)).frame(width: 52, height: 52).offset(x: 10, y: 10)
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        .accessibilityHidden(true)
    }
}

/// The winter hat, in the gremlin's 200×220 design space. Option D of S36 is antlers.
struct WinterHat: View {
    var body: some View {
        if Variant.on("S36B") { santa }
        else if Variant.on("S36C") { earmuffs }
        else if Variant.on("S36D") { antlers }
        else { bobble }
    }

    private var bobble: some View {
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

    private var santa: some View {
        ZStack(alignment: .topTrailing) {
            NightcapShape().fill(Color(hex: 0xD62828))
                .overlay(NightcapShape().stroke(Color(hex: 0x9E1B1B), lineWidth: 2))
                .frame(width: 88, height: 56)
            Circle().fill(.white).frame(width: 20, height: 20).offset(x: 8, y: 4)
            Capsule().fill(.white).frame(width: 96, height: 18).offset(x: 4, y: 44)
        }
        .offset(y: 2)
    }

    private var earmuffs: some View {
        ZStack {
            HeadbandShape().stroke(Color(hex: 0x3B4BD8), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .frame(width: 136, height: 52)
                .offset(y: -6)
            ForEach([-1.0, 1.0], id: \.self) { side in
                ZStack {
                    Circle().fill(Color(hex: 0xFF6FB5)).frame(width: 40, height: 40)
                    Circle().fill(.white.opacity(0.35)).frame(width: 18, height: 18).offset(x: -6, y: -7)
                }
                .offset(x: side * 68, y: 18)
            }
        }
    }

    private var antlers: some View {
        ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                AntlerShape()
                    .stroke(Color(hex: 0x8A5A2B), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .frame(width: 44, height: 56)
                    .scaleEffect(x: side, y: 1)
                    .offset(x: side * 30, y: -14)
            }
            // A sprig of holly between them.
            HStack(spacing: -4) {
                Ellipse().fill(Color(hex: 0x2E8B3A)).frame(width: 20, height: 10).rotationEffect(.degrees(-25))
                Ellipse().fill(Color(hex: 0x2E8B3A)).frame(width: 20, height: 10).rotationEffect(.degrees(25))
            }
            .offset(y: 12)
            HStack(spacing: 2) {
                Circle().fill(Color(hex: 0xE63946)).frame(width: 9, height: 9)
                Circle().fill(Color(hex: 0xE63946)).frame(width: 9, height: 9)
            }
            .offset(y: 8)
        }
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

private struct HeadbandShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.9))
        return p
    }
}

/// One antler, rising from the bottom left, branching right.
private struct AntlerShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX * 0.2, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 4, y: r.minY + 4), control: CGPoint(x: r.maxX * 0.45, y: r.midY))
        p.move(to: CGPoint(x: r.maxX * 0.3, y: r.maxY * 0.62))
        p.addLine(to: CGPoint(x: r.maxX - 4, y: r.maxY * 0.36))
        p.move(to: CGPoint(x: r.maxX * 0.22, y: r.maxY * 0.36))
        p.addLine(to: CGPoint(x: r.maxX * 0.62, y: r.minY + 6))
        return p
    }
}
