import SwiftUI
import MenaceCore

/// Back after a long absence, the gremlin holds a grudge, and the grudge is the thing to share.
/// Options for review: S37B–D (how home offers it) and S38B–D (the card).
enum GrudgeText {
    /// "2 days, 4 hours", in the player's language.
    static func long(_ away: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = away >= 86_400 ? [.day, .hour] : [.hour, .minute]
        f.maximumUnitCount = 2
        return f.string(from: away) ?? ""
    }

    /// "2d 4h", for the stamp.
    static func short(_ away: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = away >= 86_400 ? [.day, .hour] : [.hour, .minute]
        f.maximumUnitCount = 2
        return f.string(from: away) ?? ""
    }

    static var pose: GremlinPose {
        var p = GremlinPose.pose(for: .furious)
        p.look = .zero
        return p
    }
}

// MARK: Home: how it's offered

/// S37B: a dark chip above the buttons.
struct GrudgeChip: View {
    var share: () -> Void

    var body: some View {
        Button(action: share) {
            Label("Share its grudge", systemImage: "camera.fill")
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Ink.eye)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(Ink.body, in: Capsule())
                .overlay(Capsule().stroke(Color(hex: 0xFF3B3B), lineWidth: 2))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        }
        .buttonStyle(SquishButtonStyle())
        .padding(.bottom, 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// S37C: a cream card that says how long, with a share button.
struct GrudgeBanner: View {
    let away: TimeInterval
    var share: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LF("Gone %@.", GrudgeText.long(away)))
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Text("It noticed.")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .opacity(0.7)
            }
            .foregroundStyle(Ink.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: share) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .lineLimit(1)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Ink.body, in: Capsule())
                    .foregroundStyle(Ink.eye)
            }
            .buttonStyle(SquishButtonStyle())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(12)
        .background(Ink.eye, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.bottom, 12)
        .environment(\.colorScheme, .light)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// S37D: a red rubber stamp slapped across the gremlin. Tap it to share.
struct GrudgeStamp: View {
    let away: TimeInterval
    var share: () -> Void
    private let red = Color(hex: 0xE0242B)

    var body: some View {
        Button(action: share) {
            VStack(spacing: 0) {
                Text("IGNORED")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                Text(GrudgeText.short(away))
                    .font(.system(size: 24, weight: .black, design: .rounded))
                Label("tap to share", systemImage: "square.and.arrow.up")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .padding(.top, 2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(red)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Ink.eye.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(red, lineWidth: 4))
            .rotationEffect(.degrees(-12))
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel(LF("Ignored for %@. Share", GrudgeText.long(away)))
    }
}

// MARK: The card (360 × 450, also the video)

/// S38B: the usual card, furious, with how long it was ignored in its bubble.
struct GrudgeCard: View {
    let state: PetState
    let away: TimeInterval
    var time: Double?

    var body: some View {
        ZStack {
            FuriousSky()
            VStack(spacing: 10) {
                Spacer(minLength: 12)
                CardBubble(text: LF("Ignored for %@.", GrudgeText.long(away)), time: time)
                GremlinView(pose: GrudgeText.pose, hat: state.wardrobe.hat, neck: state.wardrobe.neck, fur: state.wardrobe.fur,
                            size: 150, animated: false, frameTime: time.map { 1000 + $0 })
                Text(state.titleName)
                    .font(.system(size: 40, weight: .black, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("holds a grudge")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .opacity(0.9)
                Spacer(minLength: 6)
                Text("Little Menace")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .opacity(0.7)
                    .padding(.bottom, 14)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
        }
        .frame(width: 360, height: 450)
    }
}

/// S38C: an itemised receipt for the neglect.
struct GrudgeReceipt: View {
    let state: PetState
    let away: TimeInterval
    var time: Double?

    var body: some View {
        let hours = away / 3600
        ZStack {
            FuriousSky()
            VStack(spacing: -18) {
                GremlinView(pose: GrudgeText.pose, hat: state.wardrobe.hat, neck: state.wardrobe.neck, fur: state.wardrobe.fur,
                            size: 104, animated: false, frameTime: time.map { 1000 + $0 })
                    .zIndex(1)
                VStack(alignment: .leading, spacing: 7) {
                    Text("GRUDGE RECEIPT")
                        .font(.system(size: 22, weight: .black, design: .monospaced))
                        .frame(maxWidth: .infinity)
                    Text(state.titleName.uppercased())
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                    rule
                    row(L("Time ignored"), GrudgeText.short(away))
                    row(L("Snacks owed"), "\(max(1, Int(hours / 4)))")
                    row(L("Pets owed"), "\(max(1, Int(hours / 2)))")
                    row(L("Apologies"), "0")
                    rule
                    row(L("FORGIVEN"), L("NO"), bold: true)
                    Text("keep this receipt. it will.")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .foregroundStyle(Ink.body)
                .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 18)
                .background(Ink.cream)
                .frame(width: 270)
                .rotationEffect(.degrees(-2))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                Text("Little Menace")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 34)
            }
        }
        .frame(width: 360, height: 450)
    }

    private var rule: some View {
        Text(String(repeating: "- ", count: 20))
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .lineLimit(1)
            .opacity(0.5)
    }

    private func row(_ label: String, _ value: String, bold: Bool = false) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        .font(.system(size: bold ? 18 : 15, weight: bold ? .black : .bold, design: .monospaced))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// S38D: a missing poster, for the owner.
struct MissingPoster: View {
    let state: PetState
    let away: TimeInterval
    var time: Double?

    var body: some View {
        ZStack {
            Ink.cream
            VStack(spacing: 6) {
                Text("MISSING")
                    .font(.system(size: 64, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: 0xE0242B))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("ONE OWNER")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                ZStack {
                    FuriousSky()
                    GremlinView(pose: GrudgeText.pose, hat: state.wardrobe.hat, neck: state.wardrobe.neck, fur: state.wardrobe.fur,
                                size: 130, animated: false, frameTime: time.map { 1000 + $0 })
                }
                .frame(width: 230, height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Ink.body, lineWidth: 3))
                .padding(.vertical, 4)
                Text(LF("Last seen %@ ago.", GrudgeText.long(away)))
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                Text(LF("If found, return to %@.", state.titleName))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .opacity(0.8)
                Text("Reward: one snack.")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .opacity(0.8)
                Text("Little Menace")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .opacity(0.5)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Ink.body)
            .padding(.horizontal, 18)
        }
        .frame(width: 360, height: 450)
    }
}
