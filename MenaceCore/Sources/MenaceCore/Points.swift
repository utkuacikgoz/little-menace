import Foundation

/// Why points moved. Gains mirror the XP sources; losses come from neglect or pushing too hard.
public enum PointReason: String, Codable, CaseIterable, Sendable {
    // Gains
    case fed, petted, played, challenge, discovery, stampBonus, weeklyGift, mischief, cleaned
    // Losses
    case hungry, wokeEarly, wornOut, forceFed, poked

    public var isPenalty: Bool {
        switch self {
        case .hungry, .wokeEarly, .wornOut, .forceFed, .poked: return true
        default: return false
        }
    }

    public var symbol: String {
        switch self {
        case .fed: return "fork.knife"
        case .petted: return "hand.raised.fill"
        case .played: return "tennisball.fill"
        case .challenge: return "checkmark.seal.fill"
        case .discovery: return "sparkle.magnifyingglass"
        case .stampBonus: return "seal.fill"
        case .weeklyGift: return "gift.fill"
        case .mischief: return "flame.fill"
        case .cleaned: return "sparkles"
        case .hungry: return "fork.knife.circle"
        case .wokeEarly: return "alarm.fill"
        case .wornOut: return "battery.0percent"
        case .forceFed: return "hand.raised.slash.fill"
        case .poked: return "hand.point.up.left.fill"
        }
    }

    /// How it works, for the rules list.
    public var rule: String {
        let careCap = Loc.f("up to %lld a day from care", Tuning.careXPPerDayCap)
        switch self {
        case .fed: return Loc.f("+%lld per snack, %@", Tuning.feedXP, careCap)
        case .petted: return Loc.f("+%lld per pet, %@", Tuning.petXP, careCap)
        case .played: return Loc.f("+%lld to +%lld per round", Tuning.activityBaseXP, Tuning.activityBaseXP + Tuning.activityBonusXP)
        case .challenge: return Loc.f("+%lld for today's challenge", Tuning.challengeXP)
        case .discovery: return Loc.f("+%lld for each discovery", Tuning.discoveryXP)
        case .stampBonus: return Loc.f("+%lld at %lld stamps in a week", Tuning.stampMilestoneXP, Tuning.stampsForBonus)
        case .weeklyGift: return Loc.f("+%lld when you already own every gift", Tuning.giftFallbackXP)
        case .mischief: return Loc.f("+%lld for dealing with mischief", Tuning.mischiefXP)
        case .cleaned: return Loc.f("+%lld for cleaning up after it", Tuning.cleanXP)
        case .hungry: return Loc.f("−%lld every hour it's over %lld%% hungry", Tuning.hungryPenaltyPerHour, 100 - Int(Tuning.hungryBelow))
        case .wokeEarly: return Loc.f("−%lld for waking it within %lld minutes", Tuning.wokeEarlyPenalty, Int(Tuning.restfulNap / 60))
        case .wornOut: return Loc.f("−%lld per round played over %lld%% sleepy", Tuning.wornOutPenalty, 100 - Int(Tuning.wornOutBelow))
        case .forceFed: return Loc.f("−%lld per snack pushed on a full belly", Tuning.forceFedPenalty)
        case .poked: return Loc.f("−%lld per pet after %lld in %lld seconds", Tuning.pokePenalty, Tuning.pokesAllowed, Int(Tuning.pokeWindow))
        }
    }

    /// Short label for the history list.
    public var label: String {
        switch self {
        case .fed: return Loc.t("Fed")
        case .petted: return Loc.t("Petted")
        case .played: return Loc.t("Played a round")
        case .challenge: return Loc.t("Daily challenge")
        case .discovery: return Loc.t("Discovery")
        case .stampBonus: return Loc.t("Weekly stamp bonus")
        case .weeklyGift: return Loc.t("Weekly gift")
        case .mischief: return Loc.t("Handled mischief")
        case .cleaned: return Loc.t("Cleaned up")
        case .hungry: return Loc.t("Left hungry")
        case .wokeEarly: return Loc.t("Woken too early")
        case .wornOut: return Loc.t("Played while worn out")
        case .forceFed: return Loc.t("Force-fed")
        case .poked: return Loc.t("Poked too much")
        }
    }
}

/// One line of the points history. Repeats of the same reason on the same day merge into one line.
public struct PointsEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(day):\(reason.rawValue):\(at.timeIntervalSince1970)" }
    public var day: String
    public var at: Date
    public var reason: PointReason
    public var amount: Int
    public var count: Int

    public init(day: String, at: Date, reason: PointReason, amount: Int, count: Int = 1) {
        self.day = day
        self.at = at
        self.reason = reason
        self.amount = amount
        self.count = count
    }
}

public struct PointsBook: Codable, Equatable, Sendable {
    /// Can go below zero: neglect costs points even before any are earned. Levels never drop.
    public var total = 0
    /// Newest last, capped at `Tuning.pointsHistoryLimit`.
    public var history: [PointsEntry] = []
    public var day = ""
    public var gainedToday = 0
    public var lostToday = 0
    /// Hours spent hungry that have not been charged yet (charged per whole hour).
    public var hungryHours = 0.0
    /// Rapid pets: start of the current burst and how many pets it holds.
    public var pokeBurstStart: Date?
    public var pokeBurst = 0

    public init() {}

    /// Applies `amount` (negative for a loss) and logs it. Returns the change actually applied.
    @discardableResult
    public mutating func apply(_ amount: Int, _ reason: PointReason, day today: String, at now: Date) -> Int {
        guard amount != 0 else { return 0 }
        if day != today {
            day = today
            gainedToday = 0
            lostToday = 0
        }
        // No daily cap on losses: they can take the total as far below zero as the player pushes it.
        let change = amount
        if change < 0 { lostToday -= change } else { gainedToday += change }
        total += change
        if var last = history.last, last.day == today, last.reason == reason {
            last.amount += change
            last.count += 1
            last.at = now
            history[history.count - 1] = last
        } else {
            history.append(PointsEntry(day: today, at: now, reason: reason, amount: change))
            if history.count > Tuning.pointsHistoryLimit { history.removeFirst(history.count - Tuning.pointsHistoryLimit) }
        }
        return change
    }
}
