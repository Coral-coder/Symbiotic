import Foundation
import Observation
import QuartzCore
import SwiftData
import SwiftUI
import UIKit

/// A body color choice on the adoption screen: body top, body bottom and accent hues in degrees.
struct CreaturePalette: Identifiable, Equatable {
    let id: Int
    let hue: Double
    let hue2: Double
    let hue3: Double

    static let all: [CreaturePalette] = [
        CreaturePalette(id: 0, hue: 205, hue2: 330, hue3: 50),   // blue to pink
        CreaturePalette(id: 1, hue: 150, hue2: 200, hue3: 330),  // mint to sky
        CreaturePalette(id: 2, hue: 25, hue2: 345, hue3: 190),   // peach to rose
        CreaturePalette(id: 3, hue: 270, hue2: 175, hue3: 40),   // lilac to teal
        CreaturePalette(id: 4, hue: 52, hue2: 10, hue3: 280),    // lemon to coral
        CreaturePalette(id: 5, hue: 185, hue2: 285, hue3: 30),   // aqua to violet
    ]
}

/// Connects the active creature (SwiftData) to the engine: pushes colors, needs and the clock,
/// turns engine events into need changes and haptics, decays needs live, and saves.
@MainActor
@Observable
final class GameModel {
    /// True while Bubble sleeps (from the engine's SLEPT / WOKE events).
    var isSleeping = false
    /// Smoothed frames per second, refreshed once a second while the readout is shown.
    var fps: Float = 0
    var showFPS = false

    // MARK: Play state (read from the engine while a mini-game runs)

    /// The mini-game running now, or nil.
    var activeGame: MiniGame?
    var score = 0
    var combo = 0
    /// Berry Rush: whole seconds left. Hide and Seek: the count while he hides, then seconds spent looking.
    var clock = 0
    var seekRound = 0
    var seekRounds = 3
    /// Hide and Seek: 0 while he hides, 1 while you look, 2 just after you found him.
    var seekPhase = 0
    /// Pond Fishing: round, total rounds, phase (0 waiting, 1 BITE!, 2 caught, 3 missed).
    var fishRound = 0
    var fishRounds = 5
    var fishPhase = 0
    /// Ball Fetch rally counter.
    var rally = 0
    /// Sound mute toggle mirrored with CuteAudio.
    var isMuted: Bool = CuteAudio.shared.isMuted
    var popups: [ScorePopup] = []
    var results: GameResult?
    var banner: Banner?
    /// What he is thinking about right now (needs, his musings, or today's news), shown in a thought bubble.
    var thought: String?
    /// Brand-new stories waiting for him to mention, newest first (only ones published in the last little while).
    @ObservationIgnored var freshNews: [NewsItem] = []
    @ObservationIgnored var lastThought: CFTimeInterval = 0
    @ObservationIgnored var lastNewsFetch: Date = .distantPast
    @ObservationIgnored var fetchingNews = false

    /// Level, streak, goals, best scores and hats for the active creature.
    var progress = PlayerProgress()
    /// How the active creature is growing up.
    var growth = Growth()
    /// Partners, babies, eggs and the nearby-friends setting.
    var family = Family.load()
    /// Nearby phones over Bluetooth (only while Find nearby friends is on).
    @ObservationIgnored let nearby = Nearby()
    /// What each of the engine's pal slots shows: "c:<creature id>", "e:<egg id>" or "v:<phone token>".
    @ObservationIgnored private var slots: [String?] = [nil, nil, nil, nil]
    /// The nearby friend visiting now (pal slot 3).
    @ObservationIgnored private var visitorToken: String?
    /// The friend we asked for an egg, waiting on their answer.
    @ObservationIgnored private var askedToken: String?
    /// True while a cuddle we started with the partner plays out.
    @ObservationIgnored private var cuddling = false

    @ObservationIgnored private(set) var creature: Creature?
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private weak var view: EngineView?

    /// The island shown before a creature is adopted; adoption keeps it, so the world doesn't change.
    let adoptionSeed: UInt32 = UInt32.random(in: 1...99_999_999)
    @ObservationIgnored private var previewPalette: CreaturePalette = CreaturePalette.all[0]

    @ObservationIgnored private var lastSecondTick: CFTimeInterval = 0
    @ObservationIgnored private var lastClockPush: CFTimeInterval = 0
    @ObservationIgnored private var lastSave: CFTimeInterval = 0
    @ObservationIgnored private var lastPetHaptic: CFTimeInterval = 0
    @ObservationIgnored private var dirty = false

    @ObservationIgnored private var softHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private var lightHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private var rigidHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private let noticeHaptic = UINotificationFeedbackGenerator()
    @ObservationIgnored private var seekLookSeconds: Float = 0
    @ObservationIgnored private var bannerToken = 0

    // MARK: - Setup

    /// Engine quality: high on devices with about 6 GB of memory or more (they report a little
    /// under 6 GiB), medium otherwise.
    static var preferredQuality: UInt32 {
        let gib = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return gib >= 5.4 ? 0 : 1
    }

    /// The island for a creature: its saved seed, or a stable hash of its id when it has none.
    func worldSeed(for creature: Creature?) -> UInt32 {
        guard let creature else { return adoptionSeed }
        if creature.worldSeed != 0 {
            return UInt32(truncatingIfNeeded: creature.worldSeed)
        }
        return GameModel.stableSeed(for: creature.id)
    }

    static func stableSeed(for id: UUID) -> UInt32 {
        // FNV-1a over the UUID string: stable across launches, unlike hashValue.
        var hash: UInt32 = 2_166_136_261
        for byte in id.uuidString.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash == 0 ? 1 : hash
    }

    func attach(_ view: EngineView) {
        self.view = view
        softHaptic = UIImpactFeedbackGenerator(style: .soft, view: view)
        lightHaptic = UIImpactFeedbackGenerator(style: .light, view: view)
        rigidHaptic = UIImpactFeedbackGenerator(style: .rigid, view: view)
        view.onEngineReady = { [weak self] engine in
            self?.engineReady(engine)
        }
        view.onFrame = { [weak self] engine in
            self?.frame(engine)
        }
        if let engine = view.engine {
            engineReady(engine)
        }
    }

    func bind(creature: Creature?, context: ModelContext) {
        self.context = context
        let changed = self.creature?.id != creature?.id
        self.creature = creature
        if changed {
            creature?.applyBackgroundDecay()
            dirty = true
            loadProgress()
        }
        if let engine = view?.engine {
            pushCreature(engine)
            pushNeeds(engine)
            pushHat(engine)
            pushGrowth(engine)
            pushStats(engine)
            pushDecor(engine)
            if changed { slots = [nil, nil, nil, nil] }
            pushPals(engine)
        }
        if changed { startNearbyIfOn() }
        CuteAudio.shared.startIfNeeded()
        syncAudioEnvironment()
    }

    /// Live color preview while picking a palette on the adoption screen.
    func preview(_ palette: CreaturePalette) {
        previewPalette = palette
        if creature == nil, let engine = view?.engine {
            pushCreature(engine)
        }
    }

    /// The Clear view setting changed: tell the engine now.
    func clearViewChanged() {
        if let engine = view?.engine { pushClearView(engine) }
    }

    /// The Home setting changed: move him into the cave or back to the nest now.
    func homeChanged() {
        if let engine = view?.engine { pushHome(engine) }
    }

    func toggleMute() {
        isMuted.toggle()
        CuteAudio.shared.isMuted = isMuted
        if !isMuted { CuteAudio.shared.uiTap() }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        CuteAudio.shared.isMuted = muted
        if !muted { CuteAudio.shared.uiTap() }
    }

    private func syncAudioEnvironment() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date.now)
        let hour = Float(parts.hour ?? 12) + Float(parts.minute ?? 0) / 60
        CuteAudio.shared.setEnvironment(
            hour: hour,
            sleeping: isSleeping,
            hasCampfire: progress.has(.campfire),
            hasChimes: progress.has(.chimes)
        )
    }

    private func engineReady(_ engine: OpaquePointer) {
        isSleeping = sym_engine_is_sleeping(engine) != 0
        pushHome(engine)
        pushCreature(engine)
        pushNeeds(engine)
        pushClock(engine)
        pushHat(engine)
        pushGrowth(engine)
        pushStats(engine)
        pushDecor(engine)
        slots = [nil, nil, nil, nil]
        pushPals(engine)
        pushClearView(engine)
        let now = CACurrentMediaTime()
        lastSecondTick = now
        lastClockPush = now
        CuteAudio.shared.startIfNeeded()
        syncAudioEnvironment()
    }

    // MARK: - Actions

    func feed() {
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_FEED))
    }

    func play() {
        rally = 0
        CuteAudio.shared.ballThrow()
        send(Int32(SYM_ACTION_PLAY))
    }

    func rest() {
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_REST))
    }

    func wake() {
        CuteAudio.shared.wake()
        send(Int32(SYM_ACTION_WAKE))
    }

    func performTrick(_ trick: Trick) {
        guard !isSleeping, activeGame == nil else { return }
        switch trick {
        case .spin: CuteAudio.shared.happyChirp()
        case .sing: CuteAudio.shared.singSong()
        case .sniff: CuteAudio.shared.dig()
        case .boing: CuteAudio.shared.hop()
        case .zoom: CuteAudio.shared.giggle(proximity: 1.0)
        }
        send(trick.engineAction)
        lightHaptic?.impactOccurred(intensity: 0.7)
    }

    /// Starts a mini-game. Feeding, the ball and resting wait until it ends.
    func start(_ game: MiniGame) {
        guard creature != nil, view?.engine != nil else { return }
        results = nil
        popups.removeAll()
        score = 0
        combo = 0
        seekRound = 0
        seekPhase = 0
        seekLookSeconds = 0
        fishRound = 1
        fishRounds = 5
        fishPhase = 0
        switch game {
        case .rush: clock = 45
        case .seek: clock = 4
        case .flutter: clock = 38
        case .fish: clock = 0
        }
        activeGame = game
        let action: Int32
        switch game {
        case .rush: action = Int32(SYM_ACTION_RUSH)
        case .seek: action = Int32(SYM_ACTION_SEEK)
        case .flutter: action = Int32(SYM_ACTION_FLUTTER)
        case .fish: action = Int32(SYM_ACTION_FISH)
        }
        send(action)
        CuteAudio.shared.happyChirp()
        lightHaptic?.impactOccurred()
    }

    /// Ends the game early. Nothing is scored.
    func stopGame() {
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_STOP_GAME))
        activeGame = nil
        popups.removeAll()
    }

    func closeResults() {
        CuteAudio.shared.uiTap()
        results = nil
    }

    func bestScore(for game: MiniGame) -> Int {
        switch game {
        case .rush: return progress.bestRush
        case .seek: return progress.bestSeek
        case .flutter: return progress.bestFlutter
        case .fish: return progress.bestFish
        }
    }

    private func send(_ action: Int32) {
        guard let engine = view?.engine else { return }
        sym_engine_action(engine, action)
    }

    // MARK: - Pushing state to the engine

    private static func wrapHue(_ value: Double) -> Float {
        var h = value.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return Float(h)
    }

    private func pushCreature(_ engine: OpaquePointer) {
        let h1: Double, h2: Double, h3: Double
        if let creature {
            h1 = creature.hue
            h2 = creature.hue2 ?? creature.hue + 40
            h3 = creature.hue3 ?? creature.hue + 300
        } else {
            h1 = previewPalette.hue
            h2 = previewPalette.hue2
            h3 = previewPalette.hue3
        }
        sym_engine_set_creature(engine, GameModel.wrapHue(h1), GameModel.wrapHue(h2), GameModel.wrapHue(h3))
    }

    private func pushNeeds(_ engine: OpaquePointer) {
        guard let creature else {
            sym_engine_set_needs(engine, 1, 1, 1)
            return
        }
        sym_engine_set_needs(engine, Float(creature.hunger), Float(creature.energy), Float(creature.happiness))
    }

    private func pushClock(_ engine: OpaquePointer) {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: Date.now)
        let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
        sym_engine_set_clock(engine, Float(hour))
    }

    // MARK: - Per frame

    private func frame(_ engine: OpaquePointer) {
        let events = sym_engine_take_events(engine)
        if events != 0 {
            apply(events: events, engine: engine)
        }
        if activeGame != nil {
            readPlay(engine, events: events)
        }

        let now = CACurrentMediaTime()
        if now - lastSecondTick >= 1 {
            lastSecondTick = now
            secondTick(engine, now: now)
        }
        if now - lastClockPush >= 30 {
            lastClockPush = now
            pushClock(engine)
        }
    }

    private static func has(_ events: UInt32, _ flag: UInt32) -> Bool {
        (events & flag) != 0
    }

    private func apply(events: UInt32, engine: OpaquePointer) {
        let now = CACurrentMediaTime()

        if GameModel.has(events, UInt32(SYM_EVENT_POKED)) {
            lightHaptic?.impactOccurred(intensity: 0.6)
            CuteAudio.shared.poke()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SPLASH)) {
            lightHaptic?.impactOccurred()
            CuteAudio.shared.splash()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)), now - lastPetHaptic > 0.12 {
            lastPetHaptic = now
            softHaptic?.impactOccurred(intensity: 0.7)
            CuteAudio.shared.petPurr()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SLEPT)), !isSleeping {
            isSleeping = true
            CuteAudio.shared.yawn()
            syncAudioEnvironment()
            grow { $0.slept += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FOUND)) {
            grow { $0.found += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_WOKE)), isSleeping {
            isSleeping = false
            CuteAudio.shared.wake()
            syncAudioEnvironment()
        }

        let palEvents = UInt32(SYM_EVENT_PAL_PETTED) | UInt32(SYM_EVENT_CUDDLED) | UInt32(SYM_EVENT_HATCHED)
            | UInt32(SYM_EVENT_PAL_ARRIVED) | UInt32(SYM_EVENT_PAL_LEFT)
        if events & palEvents != 0 {
            palEvent(events, slot: Int(sym_engine_take_pal_slot(engine)), engine: engine)
        }

        // Read play state if any event carries last_item, rally, or hint_proximity
        let extraEvents = UInt32(SYM_EVENT_GIGGLE) | UInt32(SYM_EVENT_FORAGE) | UInt32(SYM_EVENT_DIG)
            | UInt32(SYM_EVENT_BUTTERFLY) | UInt32(SYM_EVENT_TRICK) | UInt32(SYM_EVENT_RALLY)
            | UInt32(SYM_EVENT_FISH_CAST) | UInt32(SYM_EVENT_FISH_NIBBLE) | UInt32(SYM_EVENT_FISH_BITE)
            | UInt32(SYM_EVENT_FISH_CAUGHT) | UInt32(SYM_EVENT_FISH_MISS)
        var ps = SymPlayState()
        if (events & extraEvents) != 0 {
            sym_engine_play_state(engine, &ps)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_GIGGLE)) {
            CuteAudio.shared.giggle(proximity: ps.hint_proximity)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_CAST)) {
            CuteAudio.shared.splash()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_NIBBLE)) {
            CuteAudio.shared.fishNibble()
            softHaptic?.impactOccurred(intensity: 0.45)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_BITE)) {
            CuteAudio.shared.fishBite()
            rigidHaptic?.impactOccurred(intensity: 0.95)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_MISS)) {
            CuteAudio.shared.fishMiss()
            noticeHaptic.notificationOccurred(.warning)
        }

        guard let creature else { return }
        var needsChanged = false
        let charmBonus = Double(progress.charmMultiplier)

        if GameModel.has(events, UInt32(SYM_EVENT_ATE)) {
            CuteAudio.shared.nom()
            creature.hunger = clamp(creature.hunger + 0.25)
            creature.happiness = clamp(creature.happiness + 0.05)
            creature.points += 10
            needsChanged = true
            goal(.feed)
            gainXP(8)
            grow { $0.fed += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)) {
            creature.happiness = clamp(creature.happiness + 0.03)
            creature.points += 2
            needsChanged = true
            goal(.pet)
            gainXP(1)
            grow { $0.petted += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PLAYED)) {
            if GameModel.has(events, UInt32(SYM_EVENT_RALLY)) {
                rally = Int(ps.rally)
                if rally > progress.bestRally { progress.bestRally = rally }
                CuteAudio.shared.ballKick(rally: rally)
                if rally >= 2 {
                    let pt = CGPoint(x: CGFloat(ps.bubble_x), y: CGFloat(ps.bubble_y))
                    addPopup("Rally \(rally)!", kind: rally >= 5 ? .gold : .good, at: pt, visible: ps.bubble_visible != 0)
                }
            } else {
                CuteAudio.shared.ballKick(rally: 1)
            }
            let bonus = max(0, rally - 1) * 3
            creature.happiness = clamp(creature.happiness + 0.12)
            creature.energy = clamp(creature.energy - 0.06)
            creature.points += 15 + bonus
            needsChanged = true
            train(.speed, by: 1, engine: engine)
            goal(.ball)
            gainXP(6 + min(bonus, 12))
            grow { $0.played += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_TRICK)) {
            progress.tricksDone += 1
            let stars = Int((Double(8) * charmBonus).rounded())
            creature.happiness = clamp(creature.happiness + 0.06)
            creature.energy = clamp(creature.energy - 0.03)
            creature.points += stars
            needsChanged = true
            switch ps.last_item {
            case 4: train(.bounce, by: 2, engine: engine)
            case 5: train(.speed, by: 2, engine: engine)
            default: train(.charm, by: 2, engine: engine)
            }
            goal(.trick)
            gainXP(10)
            saveProgress()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FORAGE)) || GameModel.has(events, UInt32(SYM_EVENT_DIG)) {
            let dig = GameModel.has(events, UInt32(SYM_EVENT_DIG))
            progress.foragesDone += 1
            let item = DiscoveryItem.byID(Int(ps.last_item))
            let isNew = item.map { recordDiscovery($0) } ?? false
            let baseStars = item?.stars ?? (dig ? 24 : 12)
            let stars = Int((Double(baseStars) * charmBonus).rounded())
            creature.points += stars
            creature.happiness = clamp(creature.happiness + 0.06)
            needsChanged = true
            if dig {
                CuteAudio.shared.dig()
                train(.bounce, by: 1, engine: engine)
            }
            CuteAudio.shared.discoveryFanfare(rare: (item?.rare ?? false) || isNew)
            lightHaptic?.impactOccurred(intensity: 0.85)
            let pt = CGPoint(x: CGFloat(ps.bubble_x), y: CGFloat(ps.bubble_y))
            addPopup("+\(stars)", kind: (item?.rare ?? false) ? .gold : .good, at: pt, visible: ps.bubble_visible != 0)
            if let item {
                show(Banner(
                    title: isNew ? "New Find: \(item.name)!" : "Found \(item.name)",
                    subtitle: "+\(stars) stars · Field Guide \(progress.discoveries.count)/\(DiscoveryItem.all.count)",
                    symbol: item.symbol
                ))
            }
            goal(.forage)
            gainXP(isNew ? 18 : 8)
            saveProgress()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_BUTTERFLY)), activeGame == nil {
            let item = DiscoveryItem.byID(Int(ps.last_item))
            let isNew = item.map { recordDiscovery($0) } ?? false
            let stars = item?.stars ?? 12
            creature.points += stars
            creature.happiness = clamp(creature.happiness + 0.05)
            needsChanged = true
            CuteAudio.shared.discoveryFanfare(rare: isNew)
            lightHaptic?.impactOccurred(intensity: 0.7)
            if isNew, let item {
                show(Banner(title: "New Critter: \(item.name)!", subtitle: "+\(stars) stars · Logged in Field Guide", symbol: item.symbol))
            }
            train(.speed, by: 1, engine: engine)
            gainXP(isNew ? 15 : 5)
            saveProgress()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_CAUGHT)) {
            creature.hunger = clamp(creature.hunger + 0.02)
            creature.happiness = clamp(creature.happiness + 0.01)
            needsChanged = true
            grow { $0.berries += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SOUR)) {
            creature.happiness = clamp(creature.happiness - 0.01)
            needsChanged = true
        }

        if needsChanged {
            creature.lastUpdated = .now
            dirty = true
            pushNeeds(engine)
        }
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    /// Once a second: live decay (or sleep recovery), needs to the engine, throttled save.
    private func secondTick(_ engine: OpaquePointer, now: CFTimeInterval) {
        let sleeping = sym_engine_is_sleeping(engine) != 0
        if sleeping != isSleeping {
            isSleeping = sleeping
            syncAudioEnvironment()
        }
        if showFPS {
            fps = sym_engine_fps(engine)
        }
        guard let creature else { return }

        decayLive(creature)
        pushNeeds(engine)
        tickEggs(engine)
        tickThoughts(creature, now: now)

        if dirty, now - lastSave >= 10 {
            save()
        }
    }

    private func decayLive(_ creature: Creature) {
        let date = Date.now
        let elapsed = date.timeIntervalSince(creature.lastUpdated)
        guard elapsed > 0 else { return }
        if elapsed > 5 {
            // A gap this long means the app was away; the away rules apply.
            creature.applyBackgroundDecay()
            dirty = true
            return
        }
        let joyScale = progress.has(.chimes) ? 0.72 : 1.0
        let sleepDivisor = progress.has(.canopy) ? 900.0 : 1800.0
        creature.hunger = clamp(creature.hunger - elapsed / Creature.hungerLifespan)
        creature.happiness = clamp(creature.happiness - (elapsed * joyScale) / Creature.happinessLifespan)
        if isSleeping {
            creature.energy = clamp(creature.energy + elapsed / sleepDivisor)
        } else {
            creature.energy = clamp(creature.energy - elapsed / Creature.energyLifespan)
        }
        creature.lastUpdated = date
        dirty = true
    }

    private func save() {
        guard let context else { return }
        do {
            try context.save()
            dirty = false
        } catch {
            print("Symbiotic: save failed: \(error.localizedDescription)")
        }
        lastSave = CACurrentMediaTime()
    }

    // MARK: - Mini-games

    private func readPlay(_ engine: OpaquePointer, events: UInt32) {
        guard let game = activeGame else { return }
        var state = SymPlayState()
        sym_engine_play_state(engine, &state)

        let point = CGPoint(x: CGFloat(state.bubble_x), y: CGFloat(state.bubble_y))
        let visible = state.bubble_visible != 0

        if GameModel.has(events, UInt32(SYM_EVENT_CAUGHT)) {
            let gold = GameModel.has(events, UInt32(SYM_EVENT_GOLD))
            addPopup("+\(state.last_gain)", kind: gold ? .gold : .good, at: point, visible: visible)
            CuteAudio.shared.catchTarget(combo: Int(state.combo), isGold: gold)
            if game == .flutter, let item = DiscoveryItem.byID(Int(state.last_item)), recordDiscovery(item) {
                show(Banner(title: "New Critter: \(item.name)!", subtitle: "Logged in Field Guide", symbol: item.symbol))
                saveProgress()
            }
            if gold {
                rigidHaptic?.impactOccurred(intensity: 0.9)
                goal(.gold)
            } else {
                lightHaptic?.impactOccurred(intensity: 0.8)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SOUR)) {
            addPopup("\(state.last_gain)", kind: .bad, at: point, visible: visible)
            CuteAudio.shared.sour()
            noticeHaptic.notificationOccurred(.warning)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_MISSED)), combo >= 3 {
            CuteAudio.shared.berryMiss()
            softHaptic?.impactOccurred(intensity: 0.5)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FOUND)) {
            addPopup("+\(state.last_gain)", kind: .gold, at: point, visible: visible)
            CuteAudio.shared.celebrate()
            noticeHaptic.notificationOccurred(.success)
            goal(.seekFind)
            if seekLookSeconds > 0, seekLookSeconds < 10 {
                goal(.seekFast)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_CAUGHT)) {
            let rare = GameModel.has(events, UInt32(SYM_EVENT_GOLD))
            let item = DiscoveryItem.byID(Int(state.last_item))
            let label = item.map { "\($0.name) +\(state.last_gain)" } ?? "+\(state.last_gain)"
            addPopup(label, kind: rare ? .gold : .good, at: point, visible: visible)
            CuteAudio.shared.fishCatch(rare: rare || (item?.rare ?? false))
            noticeHaptic.notificationOccurred(.success)
            goal(.fishCatch)
            if let item, recordDiscovery(item) {
                show(Banner(title: "New Catch: \(item.name)!", subtitle: "Logged in Field Guide", symbol: item.symbol))
                saveProgress()
            }
        }

        if GameModel.has(events, UInt32(SYM_EVENT_GAME_OVER)) {
            finish(game, state: state)
            return
        }
        if state.game == 0 {
            // stopped some other way
            activeGame = nil
            return
        }

        if score != Int(state.score) { score = Int(state.score) }
        if combo != Int(state.combo) { combo = Int(state.combo) }
        switch game {
        case .seek:
            if seekRound != Int(state.round) { seekRound = Int(state.round) }
            if seekRounds != Int(state.rounds) { seekRounds = Int(state.rounds) }
            if seekPhase != Int(state.phase) { seekPhase = Int(state.phase) }
            if state.phase == 1 { seekLookSeconds = state.time_left }
            let shown = state.phase == 0 ? Int(state.time_left.rounded(.up)) : Int(state.time_left)
            if clock != shown { clock = shown }
        case .fish:
            if fishRound != Int(state.round) { fishRound = Int(state.round) }
            if fishRounds != Int(state.rounds) { fishRounds = Int(state.rounds) }
            if fishPhase != Int(state.phase) { fishPhase = Int(state.phase) }
        case .rush, .flutter:
            let shown = max(0, Int(state.time_left.rounded(.up)))
            if clock != shown { clock = shown }
        }
    }

    private func addPopup(_ text: String, kind: ScorePopup.Kind, at point: CGPoint, visible: Bool) {
        let place: CGPoint
        if visible, let view, point.x.isFinite, point.y.isFinite {
            place = CGPoint(x: min(max(point.x, 30), view.bounds.width - 30),
                            y: min(max(point.y, 80), view.bounds.height - 60))
        } else if let view {
            place = CGPoint(x: view.bounds.midX, y: view.bounds.midY - 60)
        } else {
            place = CGPoint(x: 200, y: 360)
        }
        let popup = ScorePopup(text: text, kind: kind, point: place)
        popups.append(popup)
        if popups.count > 8 { popups.removeFirst(popups.count - 8) }
        let id = popup.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            self?.popups.removeAll { $0.id == id }
        }
    }

    private func finish(_ game: MiniGame, state: SymPlayState) {
        activeGame = nil
        popups.removeAll()
        let total = max(0, Int(state.score))
        score = total

        let previousBest = bestScore(for: game)
        let newBest = total > previousBest
        var stars: Int
        let xp: Int
        switch game {
        case .rush:
            if newBest { progress.bestRush = total }
            stars = 5 + total
            xp = 20 + total
            goal(.rushPlay)
            goal(.rushScore, amount: total)
            goal(.combo, amount: Int(state.best_combo))
            if let engine = view?.engine { train(.speed, by: 2, engine: engine) }
        case .seek:
            if newBest { progress.bestSeek = total }
            stars = 5 + total / 4
            xp = 20 + total / 3
            if let engine = view?.engine { train(.charm, by: 2, engine: engine) }
        case .flutter:
            if newBest { progress.bestFlutter = total }
            stars = 8 + total
            xp = 22 + total
            goal(.flutterPlay)
            goal(.combo, amount: Int(state.best_combo))
            if let engine = view?.engine { train(.bounce, by: 3, engine: engine) }
        case .fish:
            if newBest { progress.bestFish = total }
            stars = 10 + total / 3
            if progress.has(.dock) { stars = Int((Double(stars) * 1.25).rounded()) }
            xp = 24 + total / 3
            if let engine = view?.engine { train(.charm, by: 2, engine: engine) }
        }
        progress.gamesPlayed += 1
        grow { $0.games += 1 }

        if let creature {
            creature.points += stars
            creature.happiness = clamp(creature.happiness + 0.2)
            creature.energy = clamp(creature.energy - 0.08)
            creature.lastUpdated = .now
            dirty = true
            if let engine = view?.engine { pushNeeds(engine) }
        }
        results = GameResult(game: game, score: total, best: max(total, previousBest), newBest: newBest && previousBest > 0,
                             stars: stars, xp: xp, caught: Int(state.caught), bestCombo: Int(state.best_combo),
                             rounds: Int(state.rounds))
        CuteAudio.shared.celebrate()
        noticeHaptic.notificationOccurred(.success)
        gainXP(xp)
        saveProgress()
    }

    // MARK: - Progress

    private func loadProgress() {
        guard let creature else {
            progress = PlayerProgress()
            growth = Growth()
            return
        }
        progress = PlayerProgress.load(for: creature.id)
        growth = Growth.load(for: creature, progress: progress)
        growth.save(for: creature.id)
        checkIn()
        growPatternIfReady()
    }

    /// New day: fresh goals, and the streak goes up (or starts over).
    private func checkIn() {
        guard let creature else { return }
        let bonus = progress.checkIn()
        if bonus > 0 {
            creature.points += bonus
            dirty = true
            if progress.streak > 1 {
                show(Banner(title: "Day \(progress.streak) in a row", subtitle: "+\(bonus) stars for coming back", symbol: "flame.fill"))
            }
        }
        saveProgress()
    }

    private func saveProgress() {
        guard let creature else { return }
        progress.save(for: creature.id)
    }

    private func goal(_ kind: GoalKind, amount: Int = 1) {
        guard creature != nil else { return }
        if progress.advance(kind, by: amount) {
            noticeHaptic.notificationOccurred(.success)
            show(Banner(title: "Goal done", subtitle: "Claim it in Goals", symbol: "checkmark.seal.fill"))
        }
        saveProgress()
    }

    private func gainXP(_ amount: Int) {
        guard creature != nil, amount > 0 else { return }
        let before = progress.level
        progress.xp += amount
        let after = progress.level
        if after > before {
            let unlocked = Hat.allCases.filter { $0.level > before && $0.level <= after }
            let subtitle = unlocked.isEmpty ? "\(creature?.name ?? "Bubble") is growing up" : "New in the wardrobe: " + unlocked.map(\.title).joined(separator: ", ")
            show(Banner(title: "Level \(after)!", subtitle: subtitle, symbol: "sparkles"))
            send(Int32(SYM_ACTION_CELEBRATE))
            CuteAudio.shared.celebrate()
            noticeHaptic.notificationOccurred(.success)
        }
        saveProgress()
    }

    func claim(_ goal: DailyGoal) {
        guard let creature,
              let index = progress.goals.firstIndex(where: { $0.id == goal.id }),
              progress.goals[index].done, !progress.goals[index].claimed else { return }
        progress.goals[index].claimed = true
        creature.points += progress.goals[index].stars
        dirty = true
        CuteAudio.shared.coinClink()
        lightHaptic?.impactOccurred()
        gainXP(progress.goals[index].xp)
        saveProgress()
    }

    func buy(_ hat: Hat) {
        guard let creature, progress.level >= hat.level, creature.points >= hat.price,
              !progress.ownedHats.contains(hat.rawValue) else { return }
        creature.points -= hat.price
        dirty = true
        progress.ownedHats.append(hat.rawValue)
        wear(hat)
        CuteAudio.shared.coinClink()
        noticeHaptic.notificationOccurred(.success)
    }

    /// Puts a hat on (nil takes it off).
    func wear(_ hat: Hat?) {
        if let hat, !progress.ownedHats.contains(hat.rawValue) { return }
        progress.wornHat = hat?.rawValue ?? 0
        saveProgress()
        CuteAudio.shared.happyChirp()
        if let engine = view?.engine {
            pushHat(engine)
            sym_engine_action(engine, Int32(SYM_ACTION_CELEBRATE))
        }
    }

    func build(_ landmark: IslandLandmark) {
        guard let creature, !progress.has(landmark), creature.points >= landmark.price else { return }
        creature.points -= landmark.price
        dirty = true
        progress.builtLandmarks |= landmark.bit
        saveProgress()
        if let engine = view?.engine {
            pushDecor(engine)
            sym_engine_action(engine, Int32(SYM_ACTION_CELEBRATE))
        }
        syncAudioEnvironment()
        CuteAudio.shared.celebrate()
        noticeHaptic.notificationOccurred(.success)
        show(Banner(title: "Built \(landmark.title)!", subtitle: landmark.perk, symbol: landmark.symbol))
        gainXP(35)
    }

    @discardableResult
    private func recordDiscovery(_ item: DiscoveryItem) -> Bool {
        guard !progress.discoveries.contains(item.id) else { return false }
        progress.discoveries.append(item.id)
        return true
    }

    private func train(_ stat: StatKind, by amount: Int, engine: OpaquePointer) {
        switch stat {
        case .speed: progress.speedStat = min(100, progress.speedStat + amount)
        case .bounce: progress.bounceStat = min(100, progress.bounceStat + amount)
        case .charm: progress.charmStat = min(100, progress.charmStat + amount)
        }
        pushStats(engine)
    }

    /// Counts some care toward growing up, pushes his new look, and celebrates a new stage.
    private func grow(_ change: (inout Growth) -> Void) {
        guard let creature else { return }
        let before = growth.stage
        let trait = growth.strongest
        change(&growth)
        growth.save(for: creature.id)
        if let engine = view?.engine { pushGrowth(engine) }
        if growth.stage != before, growPatternIfReady() {
            // the pattern banner says it
        } else if growth.stage != before {
            show(Banner(title: "\(creature.name) grew into a \(growth.stage.title.lowercased())!",
                        subtitle: growth.stage == .adult ? "All grown up" : "See how in Growth",
                        symbol: "leaf.fill"))
            send(Int32(SYM_ACTION_CELEBRATE))
            CuteAudio.shared.celebrate()
            noticeHaptic.notificationOccurred(.success)
        } else if growth.stage != .baby, let now = growth.strongest, now != trait, trait == nil {
            show(Banner(title: "Something is growing", subtitle: "\(now.title): \(now.how.lowercased())", symbol: now.symbol))
        }
    }

    /// A plain blob grows his own pattern once he is a teen, from the care he got most.
    @discardableResult
    private func growPatternIfReady() -> Bool {
        guard let creature, !growth.patternGrown, growth.stage.rawValue >= Growth.Stage.teen.rawValue else { return false }
        growth.patternGrown = true
        growth.save(for: creature.id)
        guard creature.pattern == .plain else { return false }
        creature.pattern = growth.earnedPattern
        dirty = true
        if let engine = view?.engine { pushGrowth(engine) }
        show(Banner(title: "\(creature.name) grew \(creature.pattern.title.lowercased())!",
                    subtitle: "His own pattern, from how you care for him", symbol: "sparkles"))
        send(Int32(SYM_ACTION_CELEBRATE))
        CuteAudio.shared.celebrate()
        noticeHaptic.notificationOccurred(.success)
        return true
    }

    private func pushGrowth(_ engine: OpaquePointer) {
        guard let creature else {
            sym_engine_set_growth(engine, 1, 0, 0, 0, 0, 0, 0, 0)
            return
        }
        let g = growth
        sym_engine_set_growth(engine, Float(g.size), Float(g.shown(.plump)), Float(g.shown(.ears)), Float(g.shown(.tuft)),
                              Float(g.shown(.antenna)), Float(g.shown(.tail)), creature.pattern.engineID,
                              Float(0.25 + 0.75 * g.maturity))
        if nearby.isRunning { nearby.update(profile: nearbyProfile()) }
    }

    private func pushHat(_ engine: OpaquePointer) {
        sym_engine_set_accessory(engine, Int32(creature == nil ? 0 : progress.wornHat))
    }

    private func pushStats(_ engine: OpaquePointer) {
        sym_engine_set_stats(engine, progress.speedMultiplier, progress.bounceMultiplier, progress.charmMultiplier)
    }

    private func pushDecor(_ engine: OpaquePointer) {
        sym_engine_set_decor(engine, progress.builtLandmarks)
    }

    private func show(_ next: Banner) {
        bannerToken += 1
        let token = bannerToken
        banner = next
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard let self, self.bannerToken == token else { return }
            self.banner = nil
        }
    }

    // MARK: - Family: partner, eggs, babies and nearby friends

    private enum PalKind {
        static let none: Int32 = 0
        static let partner: Int32 = 1
        static let baby: Int32 = 2
        static let visitor: Int32 = 3
        static let egg: Int32 = 4
        static let family: Int32 = 5
    }

    /// How one pal looks in the engine.
    private struct PalLook {
        var kind: Int32
        var hues: (Float, Float, Float)
        var size: Float = 1
        var plump: Float = 0
        var form: (Float, Float, Float, Float) = (0, 0, 0, 0)
        var pattern: Int32 = 0
        var amount: Float = 1
    }

    /// Everyone in the save, oldest first.
    func household() -> [Creature] {
        guard let context else { return creature.map { [$0] } ?? [] }
        let all = (try? context.fetch(FetchDescriptor<Creature>(sortBy: [SortDescriptor(\.birthday)]))) ?? []
        return all.isEmpty ? (creature.map { [$0] } ?? []) : all
    }

    func partner() -> Creature? {
        guard let creature, let id = family.partner(of: creature.id) else { return nil }
        return household().first { $0.id == id }
    }

    private func growth(of member: Creature) -> Growth {
        if member.id == creature?.id { return growth }
        return Growth.load(for: member, progress: PlayerProgress.load(for: member.id))
    }

    /// "Partner, teen" or "Baby of Bubble and Coral, baby".
    func describe(_ member: Creature) -> String {
        let stage = growth(of: member).stage.title
        if let creature, family.partner(of: creature.id) == member.id {
            return "Partner, \(stage.lowercased())"
        }
        if let parents = family.parents[member.id.uuidString], !parents.isEmpty {
            return "Baby of \(parents.joined(separator: " and ")), \(stage.lowercased())"
        }
        return stage
    }

    /// The app shows the newest creature when none is picked, so pin the current one before adding anyone.
    private func pinActive() {
        guard let creature else { return }
        let key = "activeCreatureID"
        if UUID(uuidString: UserDefaults.standard.string(forKey: key) ?? "") == nil {
            UserDefaults.standard.set(creature.id.uuidString, forKey: key)
        }
    }

    private func saveFamily() {
        family.save()
    }

    func adoptPartner() {
        guard let creature, let context, partner() == nil else { return }
        pinActive()
        let used = Set(household().map(\.name))
        var name = PartnerLook.name
        var n = 2
        while used.contains(name) { name = "\(PartnerLook.name) \(n)"; n += 1 }
        let mate = Creature(name: name, hue: PartnerLook.hue, hue2: PartnerLook.hue2, hue3: PartnerLook.hue3,
                            pattern: PartnerLook.pattern, shape: .blob)
        mate.worldSeed = Int(worldSeed(for: creature))
        context.insert(mate)
        // a partner arrives as grown as he is, and at least a teen
        var g = Growth()
        g.head = max(Growth.Stage.teen.start, min(growth.points, Growth.Stage.adult.start + 200))
        g.patternGrown = true
        g.save(for: mate.id)
        family.pair(creature.id, mate.id)
        saveFamily()
        save()
        if let engine = view?.engine { pushPals(engine) }
        show(Banner(title: "\(mate.name) moved in!", subtitle: "\(creature.name) has a partner now", symbol: "heart.fill"))
        noticeHaptic.notificationOccurred(.success)
        send(Int32(SYM_ACTION_CELEBRATE))
    }

    func rename(_ member: Creature, to name: String) {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        guard !clean.isEmpty else { return }
        member.name = clean
        dirty = true
        save()
        if nearby.isRunning { nearby.update(profile: nearbyProfile()) }
    }

    /// Why a cuddle can't make an egg right now, or nil when it can.
    func cuddleBlocker(needsPartner: Bool = true) -> String? {
        guard let creature else { return "Adopt a blob first." }
        let mate = partner()
        if needsPartner, mate == nil { return "Welcome a partner first." }
        if growth.stage.rawValue < Growth.Stage.teen.rawValue {
            return "\(creature.name) needs to grow into a teen first. See Growth."
        }
        if needsPartner, let mate, growth(of: mate).stage.rawValue < Growth.Stage.teen.rawValue {
            return "\(mate.name) needs to grow into a teen first."
        }
        if !family.eggs.isEmpty { return "Wait for the egg to hatch first." }
        if isSleeping { return "\(creature.name) is asleep." }
        if creature.happiness < 0.5 { return "\(creature.name) needs to be happier first. Play with him or pet him." }
        if let next = family.nextEgg(for: creature.id) {
            return "They can make another egg \(next.formatted(.relative(presentation: .named)))."
        }
        return nil
    }

    func cuddle() {
        guard cuddleBlocker() == nil, let mate = partner(), let engine = view?.engine else { return }
        if let slot = slots.firstIndex(of: "c:" + mate.id.uuidString) {
            cuddling = true
            sym_engine_pal_action(engine, Int32(slot), 1)
        } else {
            layEgg(with: Genes(mate), partnerName: mate.name)
        }
    }

    private func layEgg(with other: Genes, partnerName: String) {
        guard let creature else { return }
        let egg = Egg(genes: Genes.mix(Genes(creature), other), parents: [creature.name, partnerName])
        family.eggs.append(egg)
        family.lastEgg[creature.id.uuidString] = .now
        saveFamily()
        if let engine = view?.engine { pushPals(engine) }
        show(Banner(title: "An egg!", subtitle: "It hatches beside the nest in about 30 minutes", symbol: "oval.portrait.fill"))
        noticeHaptic.notificationOccurred(.success)
    }

    /// Rocks the egg as it gets close, and hatches it when it's time.
    private func tickEggs(_ engine: OpaquePointer) {
        guard let egg = family.eggs.first, let slot = slots.firstIndex(of: "e:" + egg.id.uuidString) else { return }
        sym_engine_set_pal_hatch(engine, Int32(slot), Float(egg.progress))
        if egg.progress >= 1 { hatch(egg, slot: slot, engine: engine) }
    }

    private func hatch(_ egg: Egg, slot: Int, engine: OpaquePointer) {
        guard let creature, let context else { return }
        pinActive()
        let genes = egg.genes
        let baby = Creature(name: Family.babyName(avoiding: Set(household().map(\.name))), hue: genes.hue,
                            hue2: genes.hue2, hue3: genes.hue3, pattern: genes.patternType, shape: genes.shapeType)
        baby.strength = genes.strength
        baby.speed = genes.speed
        baby.vitality = genes.vitality
        baby.worldSeed = Int(worldSeed(for: creature))
        context.insert(baby)
        family.eggs.removeAll { $0.id == egg.id }
        family.parents[baby.id.uuidString] = egg.parents
        saveFamily()
        save()
        // turning the egg slot into a baby makes the engine crack it open
        slots[slot] = "c:" + baby.id.uuidString
        apply(look(for: baby), slot: slot, engine: engine)
        pushPals(engine)
        show(Banner(title: "\(baby.name) hatched!", subtitle: "Care for \(baby.name) any time in Family", symbol: "sparkles"))
        noticeHaptic.notificationOccurred(.success)
    }

    private func look(for member: Creature) -> PalLook {
        let g = growth(of: member)
        let kind: Int32
        if let creature, family.partner(of: creature.id) == member.id {
            kind = PalKind.partner
        } else if g.stage == .baby {
            kind = PalKind.baby
        } else {
            kind = PalKind.family
        }
        return PalLook(kind: kind,
                       hues: (GameModel.wrapHue(member.hue), GameModel.wrapHue(member.hue2 ?? member.hue + 40),
                              GameModel.wrapHue(member.hue3 ?? member.hue + 300)),
                       size: Float(g.size), plump: Float(g.shown(.plump)),
                       form: (Float(g.shown(.ears)), Float(g.shown(.tuft)), Float(g.shown(.antenna)), Float(g.shown(.tail))),
                       pattern: member.pattern.engineID, amount: Float(0.25 + 0.75 * g.maturity))
    }

    private func look(for egg: Egg) -> PalLook {
        PalLook(kind: PalKind.egg,
                hues: (GameModel.wrapHue(egg.genes.hue), GameModel.wrapHue(egg.genes.hue2), GameModel.wrapHue(egg.genes.hue3)),
                pattern: egg.genes.patternType.engineID)
    }

    private func look(for friend: Nearby.Profile) -> PalLook {
        PalLook(kind: PalKind.visitor,
                hues: (Float(friend.hue(0)), Float(friend.hue(1)), Float(friend.hue(2))),
                size: Float(friend.size), plump: Float(friend.plump),
                form: (Float(friend.trait(0)), Float(friend.trait(1)), Float(friend.trait(2)), Float(friend.trait(3))),
                pattern: friend.pattern, amount: Float(friend.amount))
    }

    private func apply(_ look: PalLook, slot: Int, engine: OpaquePointer) {
        sym_engine_set_pal(engine, Int32(slot), look.kind, look.hues.0, look.hues.1, look.hues.2, look.size, look.plump,
                           look.form.0, look.form.1, look.form.2, look.form.3, look.pattern, look.amount)
    }

    /// Puts the partner, an egg and up to two more of the family beside him (slots 0 to 2), and a visiting
    /// friend in slot 3. Whoever is already out keeps their slot, so nobody pops from one place to another.
    private func pushPals(_ engine: OpaquePointer) {
        guard let creature else {
            for slot in 0..<4 { sym_engine_set_pal(engine, Int32(slot), 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0) }
            slots = [nil, nil, nil, nil]
            return
        }
        var wanted: [(id: String, look: PalLook, prefer: Int?)] = []
        let others = household().filter { $0.id != creature.id }
        let mateID = family.partner(of: creature.id)
        if let mate = others.first(where: { $0.id == mateID }) {
            wanted.append(("c:" + mate.id.uuidString, look(for: mate), 0))
        }
        if let egg = family.eggs.first {
            wanted.append(("e:" + egg.id.uuidString, look(for: egg), 2))
        }
        for member in others.filter({ $0.id != mateID }).sorted(by: { $0.birthday > $1.birthday }) {
            wanted.append(("c:" + member.id.uuidString, look(for: member), nil))
        }
        wanted = Array(wanted.prefix(3))

        var next: [String?] = [nil, nil, nil, slots[3]]
        var waiting: [(id: String, look: PalLook, prefer: Int?)] = []
        for item in wanted {
            if let slot = slots[0..<3].firstIndex(of: item.id) { next[slot] = item.id } else { waiting.append(item) }
        }
        for item in waiting {
            let slot: Int?
            if let p = item.prefer, next[p] == nil, slots[p] == nil || !wanted.contains(where: { $0.id == slots[p] }) {
                slot = p
            } else {
                slot = (0..<3).first { next[$0] == nil }
            }
            if let slot { next[slot] = item.id }
        }
        for slot in 0..<3 {
            if let id = next[slot], let item = wanted.first(where: { $0.id == id }) {
                if slots[slot] != id, slots[slot] != nil {
                    sym_engine_set_pal(engine, Int32(slot), 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0)
                }
                apply(item.look, slot: slot, engine: engine)
            } else if slots[slot] != nil {
                sym_engine_set_pal(engine, Int32(slot), 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0)
            }
        }
        // the visitor: shown while they're nearby; once they head off, the engine walks them away and empties the slot
        if let token = visitorToken, let friend = nearby.friend(token) {
            if slots[3] != nil, slots[3] != "v:" + token {
                sym_engine_set_pal(engine, 3, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0)
            }
            apply(look(for: friend.profile), slot: 3, engine: engine)
            next[3] = "v:" + token
        }
        slots = next
    }

    private func palEvent(_ events: UInt32, slot: Int, engine: OpaquePointer) {
        let named = slot >= 0 && slot < 4 ? slots[slot] : nil
        if GameModel.has(events, UInt32(SYM_EVENT_PAL_PETTED)) {
            softHaptic?.impactOccurred(intensity: 0.6)
            CuteAudio.shared.petPurr()
            if let creature {
                creature.happiness = clamp(creature.happiness + 0.02)
                dirty = true
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_CUDDLED)), cuddling {
            cuddling = false
            CuteAudio.shared.celebrate()
            if let mate = partner(), cuddleBlocker() == nil {
                layEgg(with: Genes(mate), partnerName: mate.name)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_HATCHED)) {
            CuteAudio.shared.celebrate()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PAL_ARRIVED)), let named, named.hasPrefix("v:"),
           let friend = nearby.friend(String(named.dropFirst(2))), let creature {
            CuteAudio.shared.happyChirp()
            show(Banner(title: "\(friend.profile.name) came to play", subtitle: "Visiting \(creature.name) from a phone nearby",
                        symbol: "dot.radiowaves.left.and.right"))
            lightHaptic?.impactOccurred()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PAL_LEFT)), slot == 3 {
            slots[3] = nil
            visitorToken = nil
        }
    }

    // MARK: Nearby friends

    func setFindNearby(_ on: Bool) {
        family.findNearby = on
        saveFamily()
        if on {
            startNearbyIfOn()
        } else {
            nearby.stop()
            visitorLeft()
        }
    }

    private func startNearbyIfOn() {
        guard family.findNearby, creature != nil else {
            if nearby.isRunning { nearby.stop() }
            return
        }
        nearby.onNote = { [weak self] note, friend in self?.handle(note, from: friend) }
        nearby.onFriendsChanged = { [weak self] in self?.friendsChanged() }
        if nearby.isRunning {
            nearby.update(profile: nearbyProfile())
        } else {
            nearby.start(token: family.token, profile: nearbyProfile())
        }
    }

    private func nearbyProfile() -> Nearby.Profile {
        guard let creature else { return Nearby.Profile(t: family.token, n: "", h: [200, 240, 160]) }
        let g = growth
        return Nearby.Profile(t: family.token, n: creature.name,
                              h: [creature.hue, creature.hue2 ?? creature.hue + 40, creature.hue3 ?? creature.hue + 300],
                              p: Int(creature.pattern.engineID), sh: creature.shape.rawValue, s: g.size,
                              pl: g.shown(.plump), f: [g.shown(.ears), g.shown(.tuft), g.shown(.antenna), g.shown(.tail)],
                              a: 0.25 + 0.75 * g.maturity, st: g.stage.rawValue)
    }

    func visitorSlotHolds(_ token: String) -> Bool { visitorToken == token }

    private func showVisitor(_ token: String) {
        guard nearby.friend(token) != nil, let engine = view?.engine else { return }
        visitorToken = token
        pushPals(engine)
    }

    /// Sends the visitor home: walking off if the engine is running, at once otherwise.
    private func visitorLeft() {
        visitorToken = nil
        if let engine = view?.engine, slots[3] != nil {
            sym_engine_set_pal(engine, 3, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0)
        }
        slots[3] = nil
    }

    func invite(_ friend: Nearby.Friend) {
        guard nearby.send(.visit, to: friend.id) else {
            show(Banner(title: "Couldn't reach \(friend.profile.name)", subtitle: "Move a little closer and try again",
                        symbol: "dot.radiowaves.left.and.right"))
            return
        }
        showVisitor(friend.id)
        show(Banner(title: "\(friend.profile.name) is coming over", subtitle: "Watch for them walking up",
                    symbol: "dot.radiowaves.left.and.right"))
    }

    func askForEgg(_ friend: Nearby.Friend) {
        if let reason = cuddleBlocker(needsPartner: false) {
            show(Banner(title: "Not yet", subtitle: reason, symbol: "oval.portrait"))
            return
        }
        guard nearby.send(.eggAsk, to: friend.id) else {
            show(Banner(title: "Couldn't reach \(friend.profile.name)", subtitle: "Move a little closer and try again",
                        symbol: "dot.radiowaves.left.and.right"))
            return
        }
        askedToken = friend.id
        show(Banner(title: "Asked \(friend.profile.name)", subtitle: "Their phone asks them to say yes",
                    symbol: "oval.portrait"))
    }

    func answerEggAsk(_ yes: Bool) {
        guard let ask = nearby.eggAsk else { return }
        nearby.eggAsk = nil
        guard yes else {
            nearby.send(.no, to: ask.token)
            return
        }
        if let reason = cuddleBlocker(needsPartner: false) {
            nearby.send(.no, to: ask.token)
            show(Banner(title: "Not yet", subtitle: reason, symbol: "oval.portrait"))
            return
        }
        guard let friend = nearby.friend(ask.token), nearby.send(.eggYes, to: ask.token) else {
            show(Banner(title: "Couldn't reach \(ask.name)", subtitle: "They may have moved away",
                        symbol: "dot.radiowaves.left.and.right"))
            return
        }
        friendEgg(friend)
    }

    /// Both phones lay an egg that mixes their own blob with the friend's.
    private func friendEgg(_ friend: Nearby.Friend) {
        if visitorToken != friend.id { showVisitor(friend.id) }
        if let engine = view?.engine, slots[3] == "v:" + friend.id {
            sym_engine_pal_action(engine, 3, 1)
        }
        layEgg(with: friend.profile.genes, partnerName: friend.profile.name)
    }

    private func handle(_ note: Nearby.Note, from friend: Nearby.Friend?) {
        switch note.k {
        case .visit:
            guard let friend, visitorToken != friend.id, let creature else { return }
            showVisitor(friend.id)
            show(Banner(title: "\(friend.profile.name) is coming to visit", subtitle: "From a phone nearby, to play with \(creature.name)",
                        symbol: "dot.radiowaves.left.and.right"))
        case .eggAsk:
            guard let friend, let creature else { return }
            if cuddleBlocker(needsPartner: false) != nil {
                nearby.send(.no, to: friend.id)
                return
            }
            nearby.eggAsk = Nearby.EggAsk(token: friend.id, name: friend.profile.name)
            show(Banner(title: "\(friend.profile.name) would like an egg with \(creature.name)",
                        subtitle: "Answer in Family", symbol: "oval.portrait.fill"))
        case .eggYes:
            guard let friend, askedToken == friend.id else { return }
            askedToken = nil
            guard cuddleBlocker(needsPartner: false) == nil else { return }
            friendEgg(friend)
        case .no:
            guard askedToken == note.f else { return }
            askedToken = nil
            show(Banner(title: "\(friend?.profile.name ?? "Your friend") said not now", subtitle: "Maybe another time",
                        symbol: "oval.portrait"))
        case .bye:
            if visitorToken == note.f, let engine = view?.engine {
                visitorToken = nil
                sym_engine_pal_action(engine, 3, 2)
            }
        }
    }

    private func friendsChanged() {
        if let token = visitorToken, nearby.friend(token) == nil, let engine = view?.engine {
            visitorToken = nil
            sym_engine_pal_action(engine, 3, 2)
        }
    }

    /// Something in Family that wants an answer.
    var familyBadge: Int {
        (nearby.eggAsk != nil ? 1 : 0) + (family.eggs.contains { $0.progress >= 1 } ? 1 : 0)
    }

    // MARK: - App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            CuteAudio.shared.setActive(true)
            syncAudioEnvironment()
            if let creature {
                creature.applyBackgroundDecay()
                dirty = true
                NotificationService.shared.cancelAllNotifications()
                checkIn()
            }
            startNearbyIfOn()
            if let engine = view?.engine {
                pushNeeds(engine)
                pushClock(engine)
                lastClockPush = CACurrentMediaTime()
            }
        case .background:
            CuteAudio.shared.setActive(false)
            nearby.stop()
            visitorLeft()
            guard let creature else { return }
            decayLive(creature)
            save()
            NotificationService.shared.scheduleReminders(for: creature)
        default:
            break
        }
    }
}

/// A "+5" that floats up from Bubble.
struct ScorePopup: Identifiable, Equatable {
    enum Kind { case good, gold, bad }
    let id = UUID()
    let text: String
    let kind: Kind
    let point: CGPoint
}

/// How a finished mini-game went.
struct GameResult: Equatable {
    let game: MiniGame
    let score: Int
    let best: Int
    let newBest: Bool
    let stars: Int
    let xp: Int
    let caught: Int
    let bestCombo: Int
    let rounds: Int
}

/// A short note at the top of the screen (level up, streak, goal done).
struct Banner: Equatable {
    let title: String
    let subtitle: String
    let symbol: String
}
