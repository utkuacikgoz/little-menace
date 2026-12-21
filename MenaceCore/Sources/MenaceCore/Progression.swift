import Foundation

public enum ChallengeKind: String, CaseIterable, Sendable {
    case catchSix, winTug, firstTryFind, petEight, restfulNap, playAllThree

    public var target: Int {
        switch self {
        case .catchSix: return 6
        case .petEight: return 8
        case .playAllThree: return 3
        case .winTug, .firstTryFind, .restfulNap: return 1
        }
    }

    /// SF Symbol shown on the stamp card. The challenge is communicated by icon, not copy.
    public var symbol: String {
        switch self {
        case .catchSix: return "fork.knife"
        case .winTug: return "hand.draw"
        case .firstTryFind: return "eye"
        case .petEight: return "hand.raised"
        case .restfulNap: return "moon.zzz"
        case .playAllThree: return "die.face.3"
        }
    }

    /// Short VoiceOver description.
    public var spoken: String {
        switch self {
        case .catchSix: return Loc.t("Catch six snacks in one toss")
        case .winTug: return Loc.t("Win a sock tug")
        case .firstTryFind: return Loc.t("Find the gremlin on the first try")
        case .petEight: return Loc.t("Give eight pets")
        case .restfulNap: return Loc.t("Let it have a proper nap")
        case .playAllThree: return Loc.t("Play three different games")
        }
    }

    public static func forDay(_ dayKey: String) -> ChallengeKind {
        let all = allCases
        return all[Int(stableHash("challenge:" + dayKey) % UInt64(all.count))]
    }
}

public enum Discovery: String, CaseIterable, Sendable {
    case firstBite, firstNap, firstTugWin, perfectToss, firstTryFind, nightOwl
    case menace, softie, fullCard, regular, firstSnow

    public var symbol: String {
        switch self {
        case .firstBite: return "fork.knife"
        case .firstNap: return "moon.zzz.fill"
        case .firstTugWin: return "hand.draw.fill"
        case .perfectToss: return "star.fill"
        case .firstTryFind: return "eye.fill"
        case .nightOwl: return "moon.stars.fill"
        case .menace: return "flame.fill"
        case .softie: return "heart.fill"
        case .fullCard: return "seal.fill"
        case .regular: return "house.fill"
        case .firstSnow: return "snowflake"
        }
    }

    public var spoken: String {
        switch self {
        case .firstBite: return Loc.t("First snack")
        case .firstNap: return Loc.t("First nap")
        case .firstTugWin: return Loc.t("Won a sock tug")
        case .perfectToss: return Loc.t("Perfect snack toss")
        case .firstTryFind: return Loc.t("Found it on the first try")
        case .nightOwl: return Loc.t("Played after midnight")
        case .menace: return Loc.t("Turned properly menacing")
        case .softie: return Loc.t("Turned soft")
        case .fullCard: return Loc.t("Seven stamps in a week")
        case .regular: return Loc.t("Visited on five days")
        case .firstSnow: return Loc.t("Saw the first snow")
        }
    }

    /// How to earn it, shown when a locked one is tapped.
    public var hint: String {
        switch self {
        case .firstBite: return Loc.t("Feed it a snack.")
        case .firstNap: return Loc.t("Let it nap for 5 minutes.")
        case .firstTugWin: return Loc.t("Win a sock tug.")
        case .perfectToss: return Loc.t("Catch all 8 snacks in a toss.")
        case .firstTryFind: return Loc.t("Find it on your first guess.")
        case .nightOwl: return Loc.t("Play a round after midnight.")
        case .menace: return Loc.t("Let its mischief happen. Often.")
        case .softie: return Loc.t("Stop its mischief. Often.")
        case .fullCard: return Loc.t("Get a stamp all 7 days of a week.")
        case .regular: return Loc.t("Visit on 5 different days.")
        case .firstSnow: return Loc.t("Visit between 15 December and 6 January.")
        }
    }

    /// A nudge in its own voice for one not found yet: enough to chase, not the answer.
    public var teaser: String {
        switch self {
        case .firstBite: return Loc.t("Something about snacks…")
        case .firstNap: return Loc.t("It’s tired of you. Let it be.")
        case .firstTugWin: return Loc.t("It won’t let go of something.")
        case .perfectToss: return Loc.t("Eight for eight.")
        case .firstTryFind: return Loc.t("One guess. That’s all.")
        case .nightOwl: return Loc.t("Past its bedtime. And yours.")
        case .menace: return Loc.t("What if you just… let it?")
        case .softie: return Loc.t("What if you always said no?")
        case .fullCard: return Loc.t("Every day. All week.")
        case .regular: return Loc.t("Keep coming back.")
        case .firstSnow: return Loc.t("Come back when it snows.")
        }
    }
}

public enum GameEvent: Equatable, Sendable {
    case xp(Int)
    /// Points changed (negative for a loss).
    case points(Int, PointReason)
    case levelUp(Int)
    case unlocked(String)
    case discovery(Discovery)
    case challengeComplete(ChallengeKind)
    case stamp(gold: Bool)
    case stampBonus
    case weeklyGift(String)
    /// The free winter hat, given on the first visit of the winter event.
    case seasonGift(String)
    case autoWoke
}
