import SwiftUI
import MenaceCore

/// Back after a long absence, the gremlin holds a grudge, and the grudge is the thing to share:
/// a stamp across it on the home screen, and a receipt for the neglect as the card.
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

/// A red rubber stamp slapped across the gremlin. Tap it to share.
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

// MARK: The card

/// An itemised receipt for the neglect (360 × 450, also the video).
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
