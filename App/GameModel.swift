import SwiftUI
import UIKit
import WidgetKit
import MenaceCore

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let symbol: String
    var text: String?
    let spoken: String
    var sound: Sound = .stamp
}

/// Points just gained or lost, shown next to the score for a moment.
struct PointsDelta: Identifiable, Equatable {
    let id = UUID()
    let amount: Int
}

struct Bubble: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// Owns the rules engine, persistence and feedback. Views read it and call intents.
@MainActor
@Observable
final class GameModel {
    private(set) var game: Game
    private(set) var now = Date()
    private(set) var transient: Reaction?
    /// A collection reaction in progress overrides everything else.
    private(set) var specialPose: GremlinPose?
    private(set) var specialProp: String?
    private(set) var specialLine: String?
    var look: CGSize = .zero
    private(set) var bubble: Bubble?
    private(set) var toast: Toast?
    var activity: ActivityKind?
    private(set) var session: ActivitySession?
    var showReminderOffer = false
    /// The "How's your gremlin?" question is up.
    var askingMood = false
    var showNamePrompt = false
    /// First-run guide (or reopened from Settings).
    var showHowToPlay = false
    private(set) var pointsDelta: PointsDelta?
    /// What the last round earned besides points (level, stamp, gift, discovery), for the result screen.
    private(set) var roundRewards: [Toast] = []
    var homeObscured = false
    private(set) var notificationsDenied = false

    let purchases = PurchaseManager()
    let sounds = SoundPlayer()
    let haptics = Haptics()
    @ObservationIgnored private let reminders = ReminderScheduler()
    @ObservationIgnored private let napActivity = NapLiveActivity()
    @ObservationIgnored private let phone = PhoneSense()
    @ObservationIgnored private var lastPhoneReaction: [PhoneEvent: Date] = [:]
    /// Hearts around the gremlin after petting today's favourite spot.
    private(set) var flourish: PetFlourish?
    @ObservationIgnored private var flourishTask: Task<Void, Never>?
    @ObservationIgnored private let store = SharedStore.make()
    /// When this model last wrote the save, so a newer write (from a widget) is noticed and loaded.
    @ObservationIgnored private var lastSaved: Date?
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var reactionTask: Task<Void, Never>?
    @ObservationIgnored private var bubbleTask: Task<Void, Never>?
    @ObservationIgnored private var toastQueue: [Toast] = []
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var specialTask: Task<Void, Never>?
    @ObservationIgnored private var deltaTask: Task<Void, Never>?
    /// The last mood VoiceOver heard about, so a change of mood is announced once.
    @ObservationIgnored private var announcedMood: Mood = .calm

    var state: PetState { game.state }

    /// The winter event is on (15 December to 6 January).
    var isWinter: Bool { game.days.isWinter(now) }

    /// How long the player was just away, once it's long enough to hold a grudge over. Cleared once shared.
    private(set) var grudge: TimeInterval?
    func clearGrudge() { grudge = nil }
    static let grudgeAfter: TimeInterval = 8 * 3600


    init() {
        L10n.install()
        #if DEBUG
        // UI tests: `-LMReset YES` starts from a fresh the gremlin.
        if UserDefaults.standard.bool(forKey: "LMReset") { store.wipe() }
        #endif
        let (loaded, _) = store.load(now: Date())
        game = Game(state: loaded)
        game.days = Self.clock()
        lastSaved = store.lastWritten
        #if DEBUG
        // UI tests start fresh but skip the guide unless they ask for it with `-LMGuide YES`.
        if UserDefaults.standard.bool(forKey: "LMReset") && !UserDefaults.standard.bool(forKey: "LMGuide") {
            game.state.howToPlayShown = true
        }
        #endif
        showHowToPlay = !game.state.howToPlayShown
        applyPrefs()
        announcedMood = game.state.mood
        handle(game.tick(now: now))
        if game.state.pendingWake {
            game.acknowledgeWake()
            react(.wake, for: 2)
        }
        purchases.onEntitlementsChanged = { [weak self] owned in self?.entitlementsChanged(owned) }
        if !game.state.isAsleep { napActivity.end() } // one left over from a nap that ended while the app was closed
        NotificationCenter.default.addObserver(forName: .lmSaveChangedElsewhere, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfChangedElsewhere(force: true) }
        }
    }

    /// The player's calendar. Tests and screenshot tours keep winter off unless `-LMSeason winter` asks for it.
    private static func clock() -> DayClock {
        var clock = DayClock(timeZone: .current)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "LMReset") || UserDefaults.standard.string(forKey: "LMSeason") != nil {
            clock.forceWinter = UserDefaults.standard.string(forKey: "LMSeason") == "winter"
        }
        #endif
        return clock
    }

    // MARK: Lifecycle

    func start() async {
        await purchases.refreshEntitlements()
        await purchases.loadProducts()
        notificationsDenied = state.prefs.remindersEnabled ? !(await reminders.isAuthorized()) : false
        #if DEBUG
        // Idle-act screenshots show only what the act itself says.
        if ["idleAct", "phone", "pet"].contains(UserDefaults.standard.string(forKey: "LMScreen")) { return }
        #endif
        askHowItsGoingIfDue()
        if bubble == nil && !homeObscured { say(.idle) }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            refreshClock()
            startTicker()
            startPhoneSense()
        case .background:
            phone.stop()
            // A round interrupted by leaving the app is dropped: no cost, no reward.
            if session != nil || game.state.session != nil { cancelActivity() }
            ticker?.cancel()
            save()
            replanReminders()
            WidgetCenter.shared.reloadAllTimelines()
        default:
            break
        }
    }

    /// Time zone or clock changed, or the app returned to the foreground.
    func refreshClock() {
        reloadIfChangedElsewhere()
        NSTimeZone.resetSystemTimeZone()
        game.days = Self.clock()
        now = Date()
        let away = now.timeIntervalSince(game.state.lastSimulated)
        if away >= Self.grudgeAfter { grudge = away }
        handle(game.tick(now: now))
        if game.state.pendingWake {
            game.acknowledgeWake()
            napActivity.end()
            react(.wake, for: 2)
        }
        save()
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, !Task.isCancelled else { return }
                self.now = Date()
                self.handle(self.game.tick(now: self.now))
                if self.game.state.pendingWake {
                    self.game.acknowledgeWake()
                    self.napActivity.end()
                    self.react(.wake, for: 2)
                    self.sounds.play(.pop)
                    self.say(.wake)
                }
                if !self.homeObscured && !self.showHowToPlay && self.activity == nil && !self.showNamePrompt && !self.showReminderOffer && self.bubble == nil && self.specialPose == nil {
                    // Now and then it does something on its own instead of talking.
                    let roll = Double.random(in: 0..<1, using: &self.rng)
                    if !self.state.isAsleep && self.state.mood < .angry && self.transient == nil && roll < 0.35,
                       let act = IdleAct.all.randomElement(using: &self.rng) {
                        self.performIdle(act)
                    } else {
                        self.say(.idle, chance: 0.55)
                    }
                }
            }
        }
    }

    // MARK: Pose

    var pose: GremlinPose {
        if state.isAsleep { return .pose(for: .asleep) }
        if let specialPose { return specialPose }
        var p = transient.map(GremlinPose.pose(for:)) ?? GremlinPose.base(asleep: state.isAsleep, energy: state.needs.energy, mood: state.mood)
        if transient == nil || transient == .attention { p.look = look }
        return p
    }

    // MARK: The phone

    /// A low battery, a charger or a shake: it notices, at most every 30 seconds each.
    private func startPhoneSense() {
        phone.start { [weak self] event, percent in self?.phoneEvent(event, percent: percent) }
    }

    private func phoneEvent(_ event: PhoneEvent, percent: Int) {
        guard !state.isAsleep, !homeObscured, activity == nil, !showHowToPlay,
              specialPose == nil, transient == nil else { return }
        if let last = lastPhoneReaction[event], Date().timeIntervalSince(last) < 30 { return }
        guard let act = IdleAct.phone(event.rawValue, percent: percent) else { return }
        lastPhoneReaction[event] = Date()
        performIdle(act)
    }

    func react(_ reaction: Reaction, for seconds: Double = 1.4) {
        cancelSpecial()
        transient = reaction
        reactionTask?.cancel()
        reactionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.transient = nil
        }
    }

    /// A drag was released or cancelled: drop the "watching your finger" face.
    func endAttention() {
        if transient == .attention { transient = nil }
        look = .zero
    }

    func say(_ reaction: Reaction, chance: Double = 1) {
        guard Double.random(in: 0..<1, using: &rng) < chance,
              let line = Lines.next(for: reaction, state: &game.state,
                                    hour: game.days.hour(Date()), winter: game.days.isWinter(Date()), using: &rng) else { return }
        showLine(line)
        save()
    }

    private func showLine(_ line: String, duration: Double = 5) {
        bubbleTask?.cancel()
        bubble = Bubble(text: line)
        bubbleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.bubble = nil
        }
        Announcer.say(LF("%@: %@", state.titleName, line))
    }

    func cancelSpecial() {
        specialTask?.cancel()
        if specialLine != nil { bubbleTask?.cancel(); bubble = nil }
        specialLine = nil
        specialPose = nil
        specialProp = nil
    }

    /// Long press: an owned collection reaction, or just a sly grin.
    func longPress() {
        guard !state.isAsleep else { return }
        let owned = Catalog.ownedReactions(entitlements: entitlements)
        guard let id = owned.randomElement(using: &rng) else {
            react(.mischief, for: 1.2)
            say(.mischief, chance: 0.5)
            return
        }
        performSpecial(id)
    }

    /// Plays an authored reaction. Also used for the wardrobe preview before purchase.
    func performSpecial(_ id: String) {
        guard let special = SpecialReaction.find(id) else { return }
        specialTask?.cancel()
        specialProp = special.prop
        specialLine = special.line
        showLine(special.line, duration: special.beats.reduce(0) { $0 + $1.seconds } + 2)
        sounds.play(.boing)
        specialTask = Task { [weak self] in
            for beat in special.beats {
                guard let self, !Task.isCancelled else { return }
                self.specialPose = beat.pose
                self.haptics.play(.squish, intensity: 0.5)
                try? await Task.sleep(for: .seconds(beat.seconds))
            }
            guard let self, !Task.isCancelled else { return }
            self.specialPose = nil
            self.specialProp = nil
        }
    }

    /// Plays one idle act (a sneeze, a yawn…). `holdPeak` stops on the big moment (screenshots).
    func performIdle(_ act: IdleAct, holdPeak: Bool = false) {
        specialTask?.cancel()
        showLine(act.line, duration: holdPeak ? 30 : act.beats.reduce(0) { $0 + $1.seconds } + 1.5)
        specialTask = Task { [weak self] in
            for (i, beat) in act.beats.enumerated() {
                guard let self, !Task.isCancelled else { return }
                self.specialPose = beat.pose
                if i == act.peak { self.haptics.play(.squish, intensity: 0.3) }
                if holdPeak && i == act.peak { return }
                try? await Task.sleep(for: .seconds(beat.seconds))
            }
            guard let self, !Task.isCancelled else { return }
            self.specialPose = nil
        }
    }

    // MARK: Care intents

    /// A pet on a particular spot: the same care, with that spot's own reaction.
    func pet(zone: PetZone, hold: Bool = false) {
        guard zone != .head, !state.isAsleep, state.mood < .angry, transient != .annoyed else { return pet() }
        let out = game.pet(now: Date())
        guard out.reaction != .annoyed else {
            react(.annoyed, for: 1.6)
            haptics.play(.nope)
            say(.annoyed, chance: 0.8)
            handle(out.events)
            save()
            return
        }
        let favourite = zone == PetSpots.favourite(dayKey: game.days.dayKey(Date()))
        if let act = IdleAct.petSpot(zone.rawValue) {
            performIdle(favourite ? IdleAct(id: act.id, line: L("that's the spot. today, anyway."), peak: act.peak, beats: act.beats) : act,
                        holdPeak: hold)
        }
        haptics.play(favourite ? .success : .squish)
        sounds.play(.pop)
        if favourite { showFlourish(.hearts, hold: hold) }
        if state.name.isEmpty && !state.namePromptShown && !hold {
            game.state.namePromptShown = true
            showNamePrompt = true
        }
        handle(out.events)
        save()
    }

    private func showFlourish(_ f: PetFlourish, hold: Bool) {
        flourishTask?.cancel()
        flourish = f
        guard !hold else { return }
        flourishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.flourish = nil
        }
    }

    func pet() {
        let out = game.pet(now: Date())
        if state.isAsleep {
            say(.asleep, chance: 0.3)
            haptics.play(.squish, intensity: 0.4)
        } else if out.reaction == .annoyed {
            react(.annoyed, for: 1.6)
            haptics.play(.nope)
            say(.annoyed, chance: 0.8)
        } else if state.mood >= .angry {
            // Still cross: it takes the pat, but grudgingly.
            react(.annoyed, for: 1.2)
            haptics.play(.squish, intensity: 0.5)
            say(.furious, chance: 0.5)
        } else {
            react(.touch)
            haptics.play(.squish)
            sounds.play(.pop)
            say(.touch, chance: 0.75)
            // Meet it first, then name it: the prompt appears once, after the first pet.
            if state.name.isEmpty && !state.namePromptShown {
                game.state.namePromptShown = true
                showNamePrompt = true
            }
        }
        handle(out.events)
        save()
    }

    /// Returns whether the gremlin ate. The feed gesture uses it to decide where the snack goes.
    @discardableResult
    func feed() -> Bool {
        let out = game.feed(now: Date())
        finishCare(out, duration: out.reaction == .puke ? 2.6 : 1.4)
        let ate = out.reaction == .feed
        if ate {
            sounds.play(.chomp)
            haptics.play(.thud, intensity: 0.6)
        } else if out.reaction == .puke {
            sounds.play(.lose)
            haptics.play(.thud)
        }
        return ate
    }

    /// Tap the puddle.
    func cleanMess() {
        let out = game.cleanMess(now: Date())
        guard out.reaction != .idle else { return }
        cancelSpecial()
        react(.touch, for: 1.2)
        showLine(L("much better."))
        sounds.play(.pop)
        haptics.play(.success)
        handle(out.events)
        save()
    }

    func toggleSleep() {
        let out = state.isAsleep ? game.wake(now: Date()) : game.sleep(now: Date())
        finishCare(out, duration: out.reaction == .asleep ? 0.1 : 2)
        if out.refusal == nil {
            if state.isAsleep { napActivity.napStarted(state) } else { napActivity.end() }
            sounds.play(state.isAsleep ? .snore : .boing)
            haptics.play(.squish, intensity: 0.5)
            if state.isAsleep { offerRemindersIfUseful() }
        }
    }

    private func finishCare(_ out: Outcome, duration: Double = 1.4) {
        cancelSpecial()
        if let refusal = out.refusal {
            react(refusal.reaction, for: 1.6)
            say(refusal.reaction)
            haptics.play(.nope)
            sounds.play(.nope)
        } else {
            if out.reaction != .asleep { react(out.reaction, for: duration) } else { transient = nil }
            say(out.reaction)
        }
        handle(out.events)
        save()
        replanReminders()
    }

    // MARK: Play intents

    func startActivity(_ kind: ActivityKind) {
        switch game.startActivity(kind, now: Date()) {
        case .success(let s):
            session = s
            activity = kind
            roundRewards = []
            haptics.play(.tap)
        case .failure(let refusal):
            react(refusal.reaction, for: 1.6)
            say(refusal.reaction)
            haptics.play(.nope)
            sounds.play(.nope)
        }
    }

    /// Returns the points the round earned (net of any penalty) so the activity can show them.
    @discardableResult
    func finishActivity(_ result: ActivityResult) -> Int {
        guard let s = session, s.kind == result.kind else { return 0 }
        let out = game.finishActivity(s, result: result, now: Date())
        guard out.refusal == nil else { return 0 }
        session = nil
        sounds.play(result.won ? .win : .lose)
        haptics.play(result.won ? .success : .tap)
        handle(out.events)
        roundRewards = toastQueue // held while the round is on screen
        save()
        return out.events.reduce(0) { total, e in
            if case .points(let n, _) = e { return total + n }
            return total
        }
    }

    /// One of its own lines about the round, for the result screen.
    func roundLine(won: Bool) -> String? {
        let line = Lines.next(for: won ? .win : .lose, state: &game.state, hour: game.days.hour(Date()), using: &rng)
        save()
        return line
    }

    /// "How's your gremlin?" on the first launch of a new version, once the gremlin has settled in.
    private func askHowItsGoingIfDue() {
        #if DEBUG
        // Screenshot tours and UI tests (`-LMScreen`) are never asked.
        if UserDefaults.standard.string(forKey: "LMScreen") != nil { return }
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard ReviewPolicy.shouldAskOnLaunch(state, now: Date(), appVersion: version) else { return }
        game.state.prefs.reviewAskedVersion = version
        save()
        Task { [weak self] in
            // Let home settle first; skip it if something else is already on screen.
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !self.showHowToPlay, !self.showNamePrompt, !self.showReminderOffer, self.activity == nil else { return }
            self.askingMood = true
        }
    }

    /// Leaving a round early (close button, interruption, backgrounding).
    func cancelActivity() {
        game.cancelActivity()
        session = nil
        activity = nil
        playHeldToasts()
    }

    func closeActivity(won: Bool?) {
        activity = nil
        playHeldToasts()
        if let won { react(won ? .win : .lose, for: 1.8); say(won ? .win : .lose, chance: 0.6) }
        offerRemindersIfUseful()
    }

    // MARK: Mischief

    var pendingMischief: MischiefEvent? { game.pendingMischief(now: now) }

    func resolveMischief(_ event: MischiefEvent, indulge: Bool) {
        let out = game.resolveMischief(event.id, indulge: indulge, now: Date())
        guard out.refusal == nil else { return }
        let choice = indulge ? event.indulge : event.redirect
        react(out.reaction, for: 2)
        showLine(choice.line)
        sounds.play(indulge ? .boing : .pop)
        haptics.play(.success)
        handle(out.events)
        save()
    }

    // MARK: Events → feedback

    private func handle(_ events: [GameEvent]) {
        for event in events {
            switch event {
            case .xp:
                break
            case .points(let amount, let reason):
                showDelta(amount)
                if amount < 0 {
                    Announcer.say(LF("Minus %lld points. %@.", -amount, reason.label))
                }
            case .levelUp(let level):
                enqueue(Toast(symbol: "arrow.up.circle.fill", text: "\(level)", spoken: LF("Level %lld", level), sound: .levelup))
                react(.levelUp, for: 2)
            case .unlocked(let id):
                let name = Catalog.item(id)?.name ?? id
                enqueue(Toast(symbol: "gift.fill", text: name, spoken: LF("Unlocked %@", name)))
            case .discovery(let d):
                enqueue(Toast(symbol: d.symbol, text: nil, spoken: LF("Discovery: %@", d.spoken)))
            case .challengeComplete(let kind):
                enqueue(Toast(symbol: "checkmark.seal.fill", text: nil, spoken: LF("Daily challenge done: %@", kind.spoken)))
            case .stamp(let gold):
                enqueue(Toast(symbol: gold ? "seal.fill" : "seal", text: "\(state.stamps.days.count)", spoken: LF("Stamp %lld this week", state.stamps.days.count)))
            case .stampBonus:
                enqueue(Toast(symbol: "sparkles", text: nil, spoken: L("Weekly bonus")))
            case .weeklyGift(let id):
                let name = Catalog.item(id)?.name ?? id
                enqueue(Toast(symbol: "gift.fill", text: name, spoken: LF("Weekly gift: %@", name)))
            case .seasonGift(let id):
                let name = Catalog.item(id)?.name ?? id
                enqueue(Toast(symbol: "snowflake", text: name, spoken: LF("Winter gift: %@", name)))
            case .autoWoke:
                break
            }
        }
        announceMoodChange()
    }

    /// Going furious blocks every game, so it must not be silent.
    private func announceMoodChange() {
        let mood = state.mood
        guard mood != announcedMood else { return }
        defer { announcedMood = mood }
        switch mood {
        case .furious: Announcer.say(LF("%@ is furious. Pet it to calm it down.", state.titleName))
        case .angry where announcedMood < .angry: Announcer.say(LF("%@ is angry.", state.titleName))
        case .calm where announcedMood >= .angry: Announcer.say(LF("%@ has calmed down.", state.titleName))
        default: break
        }
    }

    /// Merges quick changes of the same sign ("+1 +1 +1" reads as "+3").
    private func showDelta(_ amount: Int, hold: Double = 1.6) {
        if let current = pointsDelta, (current.amount > 0) == (amount > 0) {
            pointsDelta = PointsDelta(amount: current.amount + amount)
        } else {
            pointsDelta = PointsDelta(amount: amount)
        }
        deltaTask?.cancel()
        deltaTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled else { return }
            self?.pointsDelta = nil
        }
    }

    func finishHowToPlay() {
        showHowToPlay = false
        game.state.howToPlayShown = true
        save()
        if bubble == nil { say(.idle) }
    }

    private func enqueue(_ t: Toast) {
        toastQueue.append(t)
        // During a round the home screen is covered; rewards wait until the player is back.
        if toastTask == nil && activity == nil { showNextToast() }
    }

    private func playHeldToasts() {
        if toastTask == nil { showNextToast() }
    }

    private func showNextToast() {
        guard !toastQueue.isEmpty, activity == nil else {
            toast = nil
            toastTask = nil
            return
        }
        let next = toastQueue.removeFirst()
        toast = next
        sounds.play(next.sound)
        Announcer.say(next.spoken)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.showNextToast()
        }
    }

    // MARK: Wardrobe

    var entitlements: Set<String> {
        #if DEBUG
        // Screenshot tours: `-LMOwned YES` shows paid items as bought, without buying anything.
        if UserDefaults.standard.bool(forKey: "LMOwned") { return Set(Catalog.collections.map(\.id)) }
        #endif
        return purchases.entitlements
    }

    func owns(_ item: Item) -> Bool { Catalog.isOwned(item, state: state, entitlements: entitlements) }

    func equip(_ item: Item?, in slot: Slot) {
        if let item, !owns(item) { return }
        game.state.wardrobe.equip(item?.id, in: slot)
        haptics.play(.tap)
        save()
    }

    private func entitlementsChanged(_: Set<String>) {
        if Catalog.sanitize(&game.state, entitlements: entitlements) { save() }
    }

    // MARK: Settings

    func setSound(_ on: Bool) { game.state.prefs.sound = on; applyPrefs(); save() }
    func setHaptics(_ on: Bool) { game.state.prefs.haptics = on; applyPrefs(); save() }

    func setReminders(_ on: Bool) async {
        if on {
            let granted = await reminders.requestPermission()
            game.state.prefs.remindersEnabled = granted
            notificationsDenied = !granted
        } else {
            game.state.prefs.remindersEnabled = false
            notificationsDenied = false
        }
        save()
        replanReminders()
    }

    func setReminderTime(_ date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        game.state.prefs.reminderHour = c.hour ?? 18
        game.state.prefs.reminderMinute = c.minute ?? 30
        save()
        replanReminders()
    }

    func rename(_ name: String) {
        game.state.rename(name)
        showNamePrompt = false
        save()
        replanReminders()
    }

    func dismissReminderOffer() {
        showReminderOffer = false
    }

    private func offerRemindersIfUseful() {
        guard ReminderPolicy.shouldOffer(state, now: Date()) else { return }
        ReminderPolicy.markOffered(&game.state, now: Date())
        showReminderOffer = true
        save()
    }

    func reset() {
        cancelSpecial()
        reactionTask?.cancel()
        bubbleTask?.cancel()
        game.reset(now: Date())
        napActivity.end()
        Catalog.sanitize(&game.state, entitlements: entitlements)
        session = nil
        activity = nil
        transient = nil
        bubble = nil
        showNamePrompt = false
        showReminderOffer = false
        save()
        replanReminders()
        react(.wake, for: 2)
    }

    #if DEBUG
    /// Screenshot tours: `-LMScreen <name>` launch argument (DEBUG builds only).
    /// Returns a sheet for HomeView to present, if the screen is one.
    func applyDebugLaunch() -> HomeSheet? {
        guard let screen = UserDefaults.standard.string(forKey: "LMScreen") else { return nil }
        // `-LMFresh YES` keeps a day-one player (level 1, first visit) for offer screenshots.
        if !UserDefaults.standard.bool(forKey: "LMFresh") {
            game.state.xp = max(game.state.xp, Tuning.xpForLevel(4))
            game.state.counters.visitDays = max(game.state.counters.visitDays, 3)
        }
        game.state.needs = Needs(fullness: 50, energy: 60, joy: 60)
        // `-LMNeeds 20,60,25` sets fullness, energy and joy (screens with a low need).
        if let n = UserDefaults.standard.string(forKey: "LMNeeds")?.split(separator: ",").compactMap({ Double($0) }), n.count == 3 {
            game.state.needs = Needs(fullness: n[0], energy: n[1], joy: n[2])
        }
        game.state.points = Self.samplePoints(days: game.days)
        showHowToPlay = screen == "howToPlay"
        // `-LMDelta 18` shows a gain by the score, `-LMLoss 3` a loss (a leading minus would read as a flag).
        let gain = UserDefaults.standard.integer(forKey: "LMDelta"), loss = UserDefaults.standard.integer(forKey: "LMLoss")
        if gain != 0 || loss != 0 { showDelta(gain > 0 ? gain : -loss, hold: 60) }
        if let theme = UserDefaults.standard.string(forKey: "LMTheme") { game.state.wardrobe.theme = theme }
        if let hat = UserDefaults.standard.string(forKey: "LMHat") { game.state.wardrobe.hat = hat }
        if let neck = UserDefaults.standard.string(forKey: "LMNeck") { game.state.wardrobe.neck = neck }
        if let fur = UserDefaults.standard.string(forKey: "LMFur") { game.state.wardrobe.fur = fur }
        // `-LMDebt 24` shows a score of −24 (a leading minus would read as a flag).
        let debt = UserDefaults.standard.integer(forKey: "LMDebt")
        if debt > 0 { game.state.points.total = -debt }
        // `-LMAway 52`: just back after 52 hours away (the grudge share).
        let awayHours = UserDefaults.standard.double(forKey: "LMAway")
        if awayHours > 0 { grudge = awayHours * 3600 }
        // Overlap checks: `-LMTemper 40` shows the temper gauge, `-LMLine "…"` a speech bubble, `-LMMess YES` the puddle.
        let temper = UserDefaults.standard.double(forKey: "LMTemper")
        if temper > 0 { game.state.temper = min(Tuning.temperMax, temper) }
        if UserDefaults.standard.bool(forKey: "LMMess") { game.state.mess = true }
        switch screen {
        case "asleep": _ = game.sleep(now: Date())
        case "grumpy":
            _ = game.sleep(now: Date())
            _ = game.wake(now: Date())
            react(.grumpyWake, for: 30)
        case "mischief", "mischiefSheet": game.state.mischief.nextAt = Date().addingTimeInterval(-1)
        case "touch": react(.touch, for: 30)
        case "annoyed":
            react(.annoyed, for: 30)
            showLine(L("too many pokes."), duration: 30)
        case "feed":
            _ = feed()
            react(.feed, for: 30)
        case "refuse":
            game.state.needs.fullness = 95
            _ = feed()
            react(.refuseFood, for: 30)
        case "dialogue": showLine(L("my alibi is adorable."), duration: 30)
        case "winter":
            // `-LMScreen winter -LMSeason winter`: the home screen during the winter event.
            showLine(L("it's snowing. on purpose?"), duration: 30)
        case "stamps":
            // A believable week: stamps so far, one gold, three discoveries, a challenge under way.
            let today = game.days.weekdayIndex(Date())
            for back in 0...min(2, today) {
                let key = game.days.dayKey(Date().addingTimeInterval(Double(-back) * 86400))
                game.state.stamps.days.append(key)
                if back == 1 { game.state.stamps.goldDays.append(key) }
            }
            for d in [Discovery.firstBite, .firstNap, .firstTugWin] { game.state.discoveries.insert(d.rawValue) }
            game.state.challenge.progress = 1
        case "furious":
            game.state.temper = Tuning.temperMax
            showLine(L("not. now."), duration: 30)
        case "puke":
            game.state.needs.fullness = 95
            for _ in 0..<Tuning.forceFeedsToPuke { _ = game.feed(now: Date()) }
            react(.puke, for: 30)
            showLine(L("bleurgh."), duration: 30)
        case "spite":
            game.state.needs.energy = 40
            _ = game.sleep(now: Date())
            _ = game.wake(now: Date())
            react(game.sleep(now: Date()).reaction, for: 30)
            showLine(L("I'm up. happy?"), duration: 30)
        case "diary":
            // A believable week for the diary and rap sheet.
            let names = ["sock", "cup", "pen", "cable", "remote", "cup", "keys"]
            game.state.diary = (0..<6).reversed().map { back in
                var d = DiaryDay(day: game.days.dayKey(Date().addingTimeInterval(Double(-back) * 86400)))
                d.feeds = [3, 2, 4, 1, 3, 2][back]; d.pets = [6, 9, 3, 12, 4, 7][back]; d.rounds = [3, 1, 4, 0, 2, 2][back]
                d.wins = [2, 1, 4, 0, 1, 2][back]; d.naps = [1, 0, 2, 1, 1, 0][back]; d.refusals = back == 2 ? 2 : 0
                d.pokes = back == 3 ? 1 : 0; d.mischief = [names[back]]
                return d
            }
            game.state.rapSheet = RapSheet()
            game.state.rapSheet.mischief = ["cup": 7, "sock": 4, "pen": 3, "cable": 2, "remote": 2]
            game.state.rapSheet.snacksRefused = 11; game.state.rapSheet.pokesResented = 23; game.state.rapSheet.pukes = 2
            return .diary
        case "pet":
            // `-LMPetZone chin` pets that spot and holds the reaction; `-LMFavourite chin` makes it today's favourite.
            if let zone = UserDefaults.standard.string(forKey: "LMPetZone").flatMap(PetZone.init(rawValue:)) {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.6))
                    self.pet(zone: zone, hold: true)
                }
            }
        case "phone":
            // `-LMPhone lowBattery` plays a phone reaction (lowBattery, charging, shake).
            if let id = UserDefaults.standard.string(forKey: "LMPhone"), PhoneEvent(rawValue: id) != nil,
               let act = IdleAct.phone(id, percent: 9) { performIdle(act, holdPeak: true) }
        case "idleAct":
            if let act = IdleAct.find(UserDefaults.standard.string(forKey: "LMAct") ?? "sneeze") { performIdle(act, holdPeak: true) }
        case "namePrompt": showNamePrompt = true
        case "reminderOffer": showReminderOffer = true
        case "reminders":
            game.state.prefs.remindersEnabled = true
            return .settings
        default: break
        }
        if let line = UserDefaults.standard.string(forKey: "LMLine") { showLine(line, duration: 30) }
        if let kind = ActivityKind(rawValue: screen) { startActivity(kind) }
        return HomeSheet(rawValue: screen)
    }

    /// A believable afternoon of points for screenshots.
    private static func samplePoints(days: DayClock) -> PointsBook {
        var book = PointsBook()
        book.total = 1180
        let start = Date().addingTimeInterval(-4 * 3600)
        let day = days.dayKey(start)
        let script: [(PointReason, Int, Int)] = [
            (.hungry, -3, 1), (.fed, 2, 2), (.petted, 1, 5), (.played, 18, 1), (.challenge, 30, 1),
            (.wokeEarly, -5, 1), (.played, 14, 1), (.poked, -1, 2), (.mischief, 5, 1), (.fed, 2, 1),
        ]
        var t = start
        for (reason, amount, times) in script {
            for _ in 0..<times {
                t = t.addingTimeInterval(9 * 60)
                book.apply(amount, reason, day: day, at: t)
            }
        }
        return book
    }
    #endif

    // MARK: Persistence

    private func applyPrefs() {
        sounds.enabled = game.state.prefs.sound
        haptics.enabled = game.state.prefs.haptics
    }

    /// A widget button or a Siri action changed the save while the app wasn't looking: pick up its state.
    func reloadIfChangedElsewhere(force: Bool = false) {
        guard let written = store.lastWritten, force || written > (lastSaved ?? .distantPast).addingTimeInterval(0.5) else { return }
        game = Game(state: store.load(now: Date()).0)
        lastSaved = written
        Catalog.sanitize(&game.state, entitlements: entitlements)
        applyPrefs()
    }

    private func save() {
        do {
            try store.save(game.state)
            lastSaved = store.lastWritten
        } catch {
            // Disk full or similar: keep playing from memory, try again on the next change.
        }
    }

    private func replanReminders() {
        let plan = ReminderPolicy.plan(state, now: Date(), days: game.days)
        let title = state.name.isEmpty ? "Little Menace" : state.name
        Task { await reminders.apply(plan, title: title) }
    }
}
