import Foundation

/// One day of what happened, for the diary. Only counts and mischief ids: nothing personal.
public struct DiaryDay: Codable, Equatable, Sendable {
    public var day: String
    public var feeds = 0
    public var pets = 0
    public var naps = 0
    public var rounds = 0
    public var wins = 0
    public var pokes = 0
    public var pukes = 0
    public var refusals = 0
    /// Mischief events resolved that day, and whether each was indulged.
    public var mischief: [String] = []
    public var indulged = 0

    public init(day: String) { self.day = day }
}

/// Lifetime offences, for the rap sheet.
public struct RapSheet: Codable, Equatable, Sendable {
    public var pokesResented = 0
    public var snacksRefused = 0
    public var pukes = 0
    public var mischief: [String: Int] = [:]
    public var indulged = 0

    public init() {}

    public var totalMischief: Int { mischief.values.reduce(0, +) }
}

public enum Diary {
    /// Days kept in the diary.
    public static let daysKept = 7

    /// One line per day, in its own voice. Days with nothing in them say so.
    /// Each fragment is its own translation key; joining and the full stop are keys too ("%@, %@", "%@ and %@", "%@.").
    public static func line(_ d: DiaryDay, name: String) -> String {
        var bits: [String] = []
        if d.feeds > 0 { bits.append(d.feeds == 1 ? Loc.t("ate a snack") : Loc.f("ate %lld snacks", d.feeds)) }
        if d.refusals > 0 { bits.append(Loc.f("refused %lld more", d.refusals)) }
        if d.pukes > 0 { bits.append(Loc.t("threw up. not sorry")) }
        if d.rounds > 0 { bits.append(d.wins == d.rounds ? Loc.f("won every game (%lld)", d.wins) : Loc.f("won %lld of %lld games", d.wins, d.rounds)) }
        if d.pets > 0 { bits.append(d.pets == 1 ? Loc.t("allowed one pet") : Loc.f("allowed %lld pets", d.pets)) }
        if d.pokes > 0 { bits.append(Loc.t("got poked too much")) }
        if d.naps > 0 { bits.append(d.naps == 1 ? Loc.t("napped") : Loc.f("napped %lld times", d.naps)) }
        for id in d.mischief.prefix(2) {
            // The English fragment (lowercased, no full stops) is the key, so translations keep their own casing.
            if let e = MischiefBook.event(id) { bits.append(Loc.t(diaryFragment(e))) }
        }
        guard !bits.isEmpty else { return Loc.t("nothing happened. suspicious.") }
        var joined = bits[0]
        if bits.count > 1 {
            for bit in bits[1..<(bits.count - 1)] { joined = Loc.f("%@, %@", joined, bit) }
            joined = Loc.f("%@ and %@", joined, bits[bits.count - 1])
        }
        let capitalized: String = joined.prefix(1).uppercased() + joined.dropFirst()
        return Loc.f("%@.", capitalized)
    }

    /// A mischief event's line as it appears mid-sentence in the diary (also its translation key).
    static func diaryFragment(_ e: MischiefEvent) -> String {
        e.lineKey.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

extension Game {
    /// Adds to today's diary entry, keeping the last week.
    mutating func logDay(_ now: Date, _ edit: (inout DiaryDay) -> Void) {
        let key = days.dayKey(now)
        if state.diary.last?.day != key { state.diary.append(DiaryDay(day: key)) }
        edit(&state.diary[state.diary.count - 1])
        if state.diary.count > Diary.daysKept { state.diary.removeFirst(state.diary.count - Diary.daysKept) }
    }
}
