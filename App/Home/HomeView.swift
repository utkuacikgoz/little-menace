import SwiftUI
import StoreKit
import MenaceCore

enum HomeSheet: String, Identifiable {
    case wardrobe, stamps, share, settings, points, diary
    #if DEBUG
    /// Screenshot tours only: the Midnight Snack page on its own.
    case collection
    #endif
    var id: String { rawValue }
}

/// The toy: one character, one bold background, three buttons. Everything else hides in a menu.
struct HomeView: View {
    @Environment(GameModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL

    @State private var sheet: HomeSheet?
    @State private var showPlay = false
    #if DEBUG
    /// Design review: the widget or nap Live Activity gallery (`-LMScreen widgets` / `nap`).
    @State private var gallery: String?
    #endif
    @State private var showMischief = false
    @GestureState private var stretch: CGSize = .zero
    /// Snack being dragged from the feed button, in the home coordinate space.
    @State private var snackAt: CGPoint?
    @State private var snackEaten = false
    // Measured in the "home" space, so the bubble and the mischief chip never sit on the top bar or the buttons.
    @State private var topBarBottom: CGFloat = 160
    @State private var bottomTop: CGFloat = 10_000
    @State private var bubbleHeight: CGFloat = 44
    @State private var chipHeight: CGFloat = 44

    var body: some View {
        @Bindable var model = model
        GeometryReader { geo in
            let petSize = min(geo.size.width * 0.72, 300)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.46)
            let mouth = CGPoint(x: center.x, y: center.y + petSize * 0.08)

            ZStack {
                ThemeBackground(themeID: model.state.wardrobe.theme, dimmed: model.state.isAsleep)

                // The winter event: snow falls behind the gremlin.
                if model.isWinter { Snowfall() }

                if model.state.mood == .furious && !model.state.isAsleep {
                    FuriousSky().transition(.opacity)
                }

                if model.state.isAsleep {
                    // Night while it naps: the background already dims; the moon says so.
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Ink.irisLight)
                        .position(x: geo.size.width * 0.2, y: geo.size.height * 0.16)
                        .accessibilityHidden(true)
                }

                behindGremlin(petSize: petSize, center: center)

                gremlin(size: petSize, center: center)

                inFrontOfGremlin(petSize: petSize, center: center)

                if model.flourish == .hearts {
                    HeartsBurst().position(x: center.x, y: center.y - petSize * 0.2)
                }

                if let bubble = model.bubble, !model.showNamePrompt, !model.showReminderOffer {
                    // Speech bubble above the head; below the gremlin while the mischief chip holds that spot.
                    SpeechBubble(text: bubble.text)
                        .accessibilityIdentifier("pet-dialogue")
                        .frame(maxWidth: geo.size.width - 64)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bubbleHeight = $0 }
                        .position(x: center.x, y: bubbleY(petSize: petSize, center: center))
                        .transition(.opacity)
                        .id(bubble.id)
                }

                if let prop = model.specialProp {
                    Image(systemName: prop)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                        .position(x: center.x - petSize * 0.55, y: center.y - petSize * 0.2)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }

                // Back after a long absence: one tap shares its grudge (options S37B–D).
                if let away = model.grudge, Variant.on("S37D"), !model.state.isAsleep {
                    GrudgeStamp(away: away) { sheet = .share }
                        .position(x: center.x + petSize * 0.22, y: center.y + petSize * 0.3)
                }

                if let event = model.pendingMischief {
                    mischiefProp(event)
                        .frame(maxWidth: geo.size.width - 140)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chipHeight = $0 }
                        // Under the top bar, clear of the bob (8 pt up), and above the head when there's room.
                        .position(x: center.x, y: max(center.y - petSize * 0.85, topBarBottom + 20 + chipHeight / 2))
                }

                if let snackAt {
                    CookieView(size: 44)
                        .scaleEffect(snackEaten ? 0.1 : 1)
                        .opacity(snackEaten ? 0 : 1)
                        .position(snackAt)
                        .allowsHitTesting(false)
                }

                VStack {
                    topBar
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("home")).maxY } action: { topBarBottom = $0 }
                    Spacer()
                    VStack {
                        // The play picker opens in the same spot, so the cards step aside while it's open.
                        if model.showNamePrompt && !showPlay { NamePrompt() }
                        else if model.showReminderOffer && !showPlay { ReminderOffer() }
                        else if let away = model.grudge, !showPlay, Variant.on("S37C") { GrudgeBanner(away: away) { sheet = .share } }
                        else if model.grudge != nil, !showPlay, Variant.on("S37B") { GrudgeChip { sheet = .share } }
                        controls(mouth: mouth)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("home")).minY } action: { bottomTop = $0 }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                if let toast = model.toast {
                    ToastChip(toast: toast)
                        .position(x: geo.size.width / 2, y: 30)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .id(toast.id)
                }
            }
            .coordinateSpace(name: "home")
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.bubble)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.toast)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: model.showReminderOffer)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: model.showNamePrompt)
            // The red sky fades in rather than flashing on.
            .animation(.easeInOut(duration: 0.6), value: model.state.mood == .furious)
            .overlayPreferenceValue(CoachAnchorKey.self) { anchors in
                if model.showHowToPlay {
                    CoachMarks(anchors: anchors)
                }
            }
            .onChange(of: sheet != nil || showMischief || model.activity != nil || model.showHowToPlay) { _, covered in
                model.homeObscured = covered
                if !covered { model.cancelSpecial() }
            }
            .onChange(of: model.activity) { _, _ in snackAt = nil }
            .onChange(of: sheet) { old, _ in
                snackAt = nil
                if old == .share { model.clearGrudge() }
            }
            .onChange(of: stretch) { _, value in
                // Gesture cancelled or released: eyes return to the player.
                if value == .zero { model.endAttention() }
            }
            .onChange(of: snackAt) { _, point in
                guard let point else { model.endAttention(); return }
                guard !snackEaten, !model.state.isAsleep else { return }
                let d = hypot(point.x - mouth.x, point.y - mouth.y)
                model.look = CGSize(width: max(-1, min(1, (point.x - mouth.x) / 120)), height: max(-1, min(1, (point.y - mouth.y) / 120)))
                if d < 160 && model.transient == nil { model.react(.attention, for: 0.6) }
            }
        }
        // "How's your gremlin?" on the first launch of an update: happy goes to Apple's rating prompt, the rest to an email.
        .alert(LF("How's %@ treating you?", model.state.displayName),
               isPresented: Binding(get: { model.askingMood }, set: { model.askingMood = $0 })) {
            Button("Love it 😀") { requestReview() }
            Button("It's OK 😐") { if let url = FeedbackMail.url(mood: "😐") { openURL(url) } }
            Button("Not great 😠") { if let url = FeedbackMail.url(mood: "😠") { openURL(url) } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Tell us straight. It helps make it better.")
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .wardrobe: WardrobeView()
            case .stamps: StampCardView()
            case .share: ShareCardSheet()
            case .settings: SettingsView()
            case .points: PointsSheet()
            case .diary: DiaryView()
            #if DEBUG
            case .collection: NavigationStack { CollectionView(collection: Catalog.collections[0]) }
            #endif
            }
        }
        .sheet(isPresented: $showMischief) {
            if let event = model.pendingMischief {
                MischiefSheet(event: event) { indulge in
                    showMischief = false
                    model.resolveMischief(event, indulge: indulge)
                }
                // Big text needs room: the line and both choices must stay reachable.
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(300), .large])
            }
        }
        .fullScreenCover(item: $model.activity) { kind in
            ActivityContainer(kind: kind)
        }
        #if DEBUG
        .task {
            if let s = model.applyDebugLaunch() { sheet = s }
            switch UserDefaults.standard.string(forKey: "LMScreen") {
            case "playPicker": showPlay = true
            case "mischiefSheet": showMischief = true
            case "widgets": gallery = "widgets"
            case "nap": gallery = "nap"
            default: break
            }
        }
        .fullScreenCover(isPresented: Binding(get: { gallery != nil }, set: { if !$0 { gallery = nil } })) {
            WidgetGallery(page: gallery ?? "widgets")
        }
        #endif
    }

    // MARK: Gremlin

    private func gremlin(size: CGFloat, center: CGPoint) -> some View {
        let drag = DragGesture(minimumDistance: 6)
            .updating($stretch) { value, state, _ in
                state = Self.rubberBand(value.translation, limit: 70)
            }
            .onChanged { value in
                guard !model.state.isAsleep else { return }
                if model.transient != .attention { model.react(.attention, for: 10) }
                model.look = CGSize(width: max(-1, min(1, value.translation.width / 80)),
                                    height: max(-1, min(1, value.translation.height / 80)))
            }
            .onEnded { value in
                let pull = hypot(value.translation.width, value.translation.height)
                model.look = .zero
                if model.state.isAsleep {
                    model.react(.asleep, for: 0.1)
                } else {
                    model.react(pull > 60 ? .play : .touch, for: 1.1)
                    model.sounds.play(.boing)
                }
                model.haptics.play(.thud, intensity: min(1, pull / 120))
            }

        return GremlinView(pose: model.pose,
                         hat: model.state.wardrobe.hat,
                         neck: model.state.wardrobe.neck,
                         fur: model.state.wardrobe.fur,
                         size: size,
                         stretch: stretch)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                // The rig draws in a 200 × 220 canvas scaled to the gremlin's size.
                model.pet(zone: PetZone(CGPoint(x: p.x * 200 / size, y: p.y * 220 / (size * 1.1))))
            }
            .onLongPressGesture(minimumDuration: 0.5) { model.longPress() }
            .gesture(drag)
            .coachTarget(.pet)
            .position(center)
            .accessibilityElement()
            .accessibilityLabel(model.state.titleName)
            .accessibilityIdentifier("pet")
            .accessibilityValue(spokenState)
            .accessibilityHint("Double tap to pet.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.pet() }
            .accessibilityAction(named: "Feed") { _ = model.feed() }
            .accessibilityAction(named: model.state.isAsleep ? L("Wake") : L("Nap")) { model.toggleSleep() }
            .accessibilityAction(named: "Tickle") { model.longPress() }
    }

    private var spokenState: String {
        let s = model.state
        if s.isAsleep { return L("Asleep") }
        var parts: [String] = []
        parts.append(s.needs.fullness < 35 ? L("Hungry") : s.needs.fullness > 85 ? L("Full") : L("Not hungry"))
        parts.append(s.needs.energy < 30 ? L("Sleepy") : L("Awake"))
        parts.append(s.needs.joy < 40 ? L("Bored") : L("Cheerful"))
        if s.personality > 0.4 { parts.append(L("Feeling menacing")) }
        if s.personality < -0.4 { parts.append(L("Feeling sweet")) }
        if s.mood > .calm { parts.append(s.mood.label) }
        if s.mess { parts.append(L("Made a mess")) }
        parts.append(LF("Level %lld", s.level))
        return parts.joined(separator: ", ")
    }

    /// Where the speech bubble's centre goes. Measured, not guessed: the top bar grows with the
    /// day's score row, the temper gauge and the text size, and the bottom with cards and the play picker.
    private func bubbleY(petSize: CGFloat, center: CGPoint) -> CGFloat {
        let half = bubbleHeight / 2, gap: CGFloat = 12
        if model.pendingMischief == nil {
            // Above the head, never under the top bar.
            return max(center.y - petSize * 0.65 - half, topBarBottom + gap + half)
        }
        // Below the gremlin, never into the buttons (the puddle's "tap to clean" makes way).
        return min(center.y + petSize * 0.61 + half, bottomTop - gap - half)
    }

    /// The speech bubble sits below the gremlin while the mischief chip holds the spot above.
    private var bubbleBelow: Bool {
        model.bubble != nil && model.pendingMischief != nil && !model.showNamePrompt && !model.showReminderOffer
    }

    static func rubberBand(_ t: CGSize, limit: CGFloat) -> CGSize {
        func band(_ v: CGFloat) -> CGFloat {
            let sign: CGFloat = v < 0 ? -1 : 1
            return sign * limit * (1 - exp(-abs(v) / limit))
        }
        return CGSize(width: band(t.width), height: band(t.height))
    }

    // MARK: Chrome

    private var topBar: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 6) {
                PointsBadge { sheet = .points }.coachTarget(.points)
                if model.state.mood > .calm && !model.state.isAsleep {
                    MoodMeter(mood: model.state.mood, temper: model.state.temper)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            // Keeps clear of the menu button on both sides, so it stays centred.
            .padding(.horizontal, 56)
            HStack {
                Spacer()
                menu
            }
        }
        .padding(.top, 4)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.pointsDelta)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.state.points.total)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.state.mood)
    }

    // MARK: Moods and mess

    /// Steam sits behind the gremlin.
    @ViewBuilder private func behindGremlin(petSize: CGFloat, center: CGPoint) -> some View {
        if model.state.mood >= .angry && !model.state.isAsleep {
            let head = CGPoint(x: center.x, y: center.y - petSize * 0.3)
            SteamPuffs(width: petSize).position(head)
        }
    }

    /// The puddle in front of its left foot (it leans away to the right after throwing up). Tap to clean.
    @ViewBuilder private func inFrontOfGremlin(petSize: CGFloat, center: CGPoint) -> some View {
        if model.state.mess {
            let spot = CGPoint(x: center.x - petSize * 0.3, y: center.y + petSize * 0.58)
            Button { model.cleanMess() } label: { Puddle() }
                .buttonStyle(SquishButtonStyle())
                .position(spot)
                .accessibilityLabel("Puddle")
                .accessibilityHint("Double tap to clean it up")
            // The label steps aside when the speech bubble, a card or the game picker needs the room.
            if !bubbleBelow && spot.y + 46 + 18 < bottomTop - 6 {
                CleanChip(text: L("tap to clean"))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true) // the puddle button already says it
                    .position(x: spot.x, y: spot.y + 46)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button { sheet = .wardrobe } label: { Label("Wardrobe", systemImage: "tshirt") }
            Button { sheet = .stamps } label: { Label("Stamps", systemImage: "seal") }
            Button { sheet = .diary } label: { Label("Diary", systemImage: "book.closed") }
            Button { sheet = .share } label: { Label("Share", systemImage: "square.and.arrow.up") }
            Button { sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title2.weight(.heavy))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge) // stays inside its circle
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel("More")
    }

    private func controls(mouth: CGPoint) -> some View {
        let needs = model.state.needs
        return VStack(spacing: 16) {
            // The game picker stacks above the buttons, so it never covers them.
            if showPlay {
                PlayPicker { kind in
                    showPlay = false
                    model.startActivity(kind)
                }
                .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 28) {
                feedButton(fullness: needs.fullness / 100, mouth: mouth)
                RingButton(ring: needs.joy / 100, label: showPlay ? L("Close games") : L("Play"), caption: needCaption(.joy, needs.joy), action: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { showPlay.toggle() }
                    model.haptics.play(.tap)
                    if showPlay { Announcer.say(L("Games: snack toss, sock tug, cushion hunt, copycat dance.")) }
                }) {
                    Image(systemName: showPlay ? "xmark" : "tennisball.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                }
                .coachTarget(.play)
                RingButton(ring: needs.energy / 100, label: model.state.isAsleep ? L("Wake") : L("Nap"),
                           caption: needCaption(.energy, needs.energy), action: {
                    showPlay = false
                    model.toggleSleep()
                }) {
                    Image(systemName: model.state.isAsleep ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                }
                .coachTarget(.nap)
            }
        }
    }

    private enum Need { case fullness, joy, energy }

    /// Needs read as what the gremlin lacks: Hungry / Bored / Sleepy, counting up.
    private func needCaption(_ need: Need, _ value: Double) -> String {
        let lack = Int(max(0, min(100, 100 - value)).rounded())
        switch need {
        case .fullness: return LF("Hungry %lld%%", lack)
        case .joy: return LF("Bored %lld%%", lack)
        case .energy: return LF("Sleepy %lld%%", lack)
        }
    }

    /// Tap: The gremlin gets a snack tossed in. Drag: carry the snack to the gremlin's mouth yourself.
    private func feedButton(fullness: Double, mouth: CGPoint) -> some View {
        let drag = DragGesture(minimumDistance: 4, coordinateSpace: .named("home"))
            .onChanged { v in
                snackEaten = false
                snackAt = v.location
            }
            .onEnded { v in
                let close = hypot(v.location.x - mouth.x, v.location.y - mouth.y) < 80
                deliverSnack(from: v.location, to: mouth, dropped: !close)
            }
        return RingButton(ring: fullness, label: L("Feed"), caption: needCaption(.fullness, fullness * 100), action: {
            showPlay = false
            model.feed()
        }) {
            CookieView(size: 34)
        }
        .simultaneousGesture(drag)
        .coachTarget(.feed)
    }

    private func deliverSnack(from: CGPoint, to mouth: CGPoint, dropped: Bool) {
        if dropped {
            withAnimation(.easeIn(duration: 0.25)) { snackEaten = true }
            clearSnack(after: 0.3)
            return
        }
        let ate = model.feed()
        if ate {
            withAnimation(.easeIn(duration: 0.15)) { snackAt = mouth; snackEaten = true }
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { snackAt = CGPoint(x: from.x, y: from.y + 140); snackEaten = true }
        }
        clearSnack(after: 0.35)
    }

    private func clearSnack(after seconds: Double) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            snackAt = nil
            snackEaten = false
        }
    }

    private func mischiefProp(_ event: MischiefEvent) -> some View {
        Button { showMischief = true } label: {
            // A chip above the gremlin that says what's going on.
            HStack(spacing: 8) {
                Image(systemName: event.prop)
                Text("Up to something…")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(Ink.body)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Ink.eye, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        }
        .buttonStyle(SquishButtonStyle())
        .phaseAnimator(reduceMotion ? [0.0] : [0.0, -8.0]) { view, y in
            view.offset(y: y)
        } animation: { _ in .easeInOut(duration: 0.8) }
        .accessibilityLabel(LF("%@ is up to something", model.state.titleName))
    }
}

private struct PlayPicker: View {
    var pick: (ActivityKind) -> Void

    @ScaledMetric(relativeTo: .caption2) private var badgeSize: CGFloat = 11

    var body: some View {
        // Four in a row; the newest game wears a NEW badge.
        HStack(spacing: 14) { snack; tug; hunt; dance }
            .padding(10)
            .background(.white.opacity(0.22), in: Capsule())
    }

    private var snack: some View { option(.snackToss, L("Snack toss"), short: L("Snack")) { CookieView(size: 30) } }
    private var tug: some View {
        option(.sockTug, L("Sock tug"), short: L("Tug")) {
            SockView(style: "stripe").scaleEffect(0.3).frame(width: 34, height: 40)
        }
    }
    private var hunt: some View {
        option(.cushionHunt, L("Cushion hunt"), short: L("Hunt")) {
            CushionView().scaleEffect(0.38).frame(width: 40, height: 30)
        }
    }
    private var dance: some View {
        option(.copycat, L("Copycat dance"), short: L("Dance")) {
            Image(systemName: "figure.dance").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
        }
        .overlay(alignment: .topTrailing) {
            Text("NEW")
                .font(.system(size: badgeSize, weight: .black, design: .rounded))
                .fixedSize()
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color(hex: 0xFF3B7F), in: Capsule())
                .offset(x: 8, y: -4)
                .accessibilityHidden(true)
        }
    }

    private func option<Icon: View>(_ kind: ActivityKind, _ label: String, short: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button { pick(kind) } label: {
            VStack(spacing: 4) {
                icon()
                    .frame(width: 56, height: 56)
                    .background(.white.opacity(0.25), in: Circle())
                Text(short)
                    .font(.system(.caption, design: .rounded).weight(.heavy))
                    .foregroundStyle(Ink.body)
            }
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel(label)
    }
}

/// One line, one field: shown once after the first pet. Skipping keeps "your gremlin";
/// a name can be given later in Settings.
private struct NamePrompt: View {
    @Environment(GameModel.self) private var model
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "pencil").font(.headline.weight(.heavy)).foregroundStyle(Ink.body.opacity(0.6))
                .accessibilityHidden(true)
            TextField("Name me?", text: $name, prompt: Text("Name me?").foregroundStyle(Ink.body.opacity(0.6)))
                .font(.system(.title3, design: .rounded).weight(.heavy))
                .foregroundStyle(Ink.body)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .onSubmit { model.rename(name) }
                .onChange(of: name) { _, new in
                    if new.count > PetState.maxNameLength { name = String(new.prefix(PetState.maxNameLength)) }
                }
                .accessibilityLabel("Name")
            Button { model.rename(name) } label: {
                Image(systemName: "checkmark").font(.headline.weight(.heavy))
                    .frame(width: 44, height: 44).background(Ink.body, in: Circle()).foregroundStyle(Ink.eye)
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Save name")
            Button { model.rename("") } label: {
                Image(systemName: "xmark").font(.headline.weight(.heavy))
                    .frame(width: 44, height: 44).background(Ink.body.opacity(0.12), in: Circle()).foregroundStyle(Ink.body)
            }
            .accessibilityLabel("Not now")
        }
        .onAppear { Announcer.say(L("Want to give it a name? Name field.")) }
        .padding(12)
        .background(Ink.eye, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.bottom, 12)
        .environment(\.colorScheme, .light) // cream card: keep the placeholder and caret dark in Dark Mode
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct ReminderOffer: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "bell.badge.fill").font(.title2)
                Text("Nudge me later?")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
            }
            HStack(spacing: 10) {
                Button(action: accept) {
                    Text("Yes, nudge me").font(.system(.headline, design: .rounded).weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Ink.body, in: Capsule()).foregroundStyle(Ink.eye)
                }
                Button { model.dismissReminderOffer() } label: {
                    Text("No thanks").font(.system(.headline, design: .rounded).weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Ink.body.opacity(0.12), in: Capsule()).foregroundStyle(Ink.body)
                }
            }
        }
        .foregroundStyle(Ink.body)
        .padding(16)
        .background(Ink.eye, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.bottom, 12)
        .environment(\.colorScheme, .light) // cream card: keep the placeholder and caret dark in Dark Mode
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func accept() {
        model.dismissReminderOffer()
        Task { await model.setReminders(true) }
    }
}
