import Foundation
import Observation
import QuartzCore
import SwiftData
import SwiftUI
import UIKit

/// A body color choice on the adoption screen and wardrobe: body top, body bottom and accent hues in degrees.
struct CreaturePalette: Identifiable, Equatable {
    let id: Int
    let name: String
    let hue: Double
    let hue2: Double
    let hue3: Double

    static let all: [CreaturePalette] = [
        CreaturePalette(id: 0, name: "Cotton Sky", hue: 205, hue2: 330, hue3: 50),
        CreaturePalette(id: 1, name: "Mint Dew", hue: 150, hue2: 200, hue3: 330),
        CreaturePalette(id: 2, name: "Peach Rose", hue: 25, hue2: 345, hue3: 190),
        CreaturePalette(id: 3, name: "Lilac Teal", hue: 270, hue2: 175, hue3: 40),
        CreaturePalette(id: 4, name: "Lemon Coral", hue: 52, hue2: 10, hue3: 280),
        CreaturePalette(id: 5, name: "Aqua Berry", hue: 185, hue2: 285, hue3: 30),
    ]
}

/// Connects the active creature (SwiftData) to the Rust engine and cute procedural audio:
/// pushes colors, patterns, stage, stats, island landmarks, needs and the clock; turns engine events
/// into cute audio, haptics, discoveries, goals, stat training, and saves.
@MainActor
@Observable
final class GameModel {
    /// True while Bubble sleeps (from the engine's SLEPT / WOKE events).
    var isSleeping = false
    /// Smoothed frames per second, refreshed once a second while the readout is shown.
    var fps: Float = 0
    var showFPS = false
    /// Audio mute toggle synced with CuteAudio.
    var isMuted: Bool = CuteAudio.shared.isMuted
    /// Compact quick-trick tray open above the bottom bar.
    var showTricks = false

    // MARK: Play state (read from the engine while a mini-game or Fetch runs)

    /// The mini-game running now, or nil.
    var activeGame: MiniGame?
    var score = 0
    var combo = 0
    /// Berry Rush / Flutter: whole seconds left. Hide & Seek: countdown or look seconds. Fishing: cast phase timer.
    var clock = 0
    var seekRound = 0
    var seekRounds = 3
    /// Hide & Seek: 0 hiding, 1 looking, 2 found. Fishing: 0 waiting/nibbling, 1 BITE!, 2 caught, 3 missed.
    var seekPhase = 0
    var fishLastCatch: String = ""
    var ballRally = 0
    var popups: [ScorePopup] = []
    var results: GameResult?
    var banner: Banner?
    var thought: String?

    /// Level, streak, goals, best scores, hats, patterns, island landmarks and Field Guide discoveries.
    var progress = PlayerProgress()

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
    @ObservationIgnored private var lastHopAudio: CFTimeInterval = 0
    @ObservationIgnored private var lastThoughtAt: CFTimeInterval = 0
    @ObservationIgnored private var dirty = false

    @ObservationIgnored private var softHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private var lightHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private var rigidHaptic: UIImpactFeedbackGenerator?
    @ObservationIgnored private let noticeHaptic = UINotificationFeedbackGenerator()
    @ObservationIgnored private var seekLookSeconds: Float = 0
    @ObservationIgnored private var bannerToken = 0
    @ObservationIgnored private var thoughtToken = 0

    // MARK: - Setup

    /// Engine quality: high on devices with about 6 GB of memory or more, medium otherwise.
    static var preferredQuality: UInt32 {
        let gib = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return gib >= 5.4 ? 0 : 1
    }

    func worldSeed(for creature: Creature?) -> UInt32 {
        guard let creature else { return adoptionSeed }
        if creature.worldSeed != 0 {
            return UInt32(truncatingIfNeeded: creature.worldSeed)
        }
        return GameModel.stableSeed(for: creature.id)
    }

    static func stableSeed(for id: UUID) -> UInt32 {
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
            if creature != nil {
                postThought(randomThought(), duration: 5.5)
            }
        }
        if let engine = view?.engine {
            pushAllState(engine)
        }
    }

    func preview(_ palette: CreaturePalette) {
        previewPalette = palette
        if creature == nil, let engine = view?.engine {
            pushCreature(engine)
        }
    }

    private func engineReady(_ engine: OpaquePointer) {
        isSleeping = sym_engine_is_sleeping(engine) != 0
        pushAllState(engine)
        pushClock(engine)
        let now = CACurrentMediaTime()
        lastSecondTick = now
        lastClockPush = now
        lastThoughtAt = now
    }

    private func pushAllState(_ engine: OpaquePointer) {
        pushCreature(engine)
        pushNeeds(engine)
        pushHat(engine)
        pushAppearance(engine)
        pushStats(engine)
        pushDecor(engine)
    }

    // MARK: - Actions

    func toggleMute() {
        isMuted.toggle()
        CuteAudio.shared.isMuted = isMuted
        if !isMuted {
            CuteAudio.shared.uiTap()
        }
    }

    func feed() {
        showTricks = false
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_FEED))
    }

    func play() {
        showTricks = false
        ballRally = 0
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_PLAY))
        postThought("Tap anywhere to toss the ball!", duration: 3.8)
    }

    func rest() {
        showTricks = false
        CuteAudio.shared.uiTap()
        send(Int32(SYM_ACTION_REST))
        postThought("Walking to my cozy nest...", duration: 3.5)
    }

    func wake() {
        showTricks = false
        CuteAudio.shared.wake()
        send(Int32(SYM_ACTION_WAKE))
        postThought("Good morning!! Ready to play!", duration: 3.5)
    }

    func doTrick(_ trick: Trick) {
        guard let creature, !isSleeping, activeGame == nil, progress.level >= trick.unlockLevel else { return }
        showTricks = false
        send(Int32(trick.rawValue))
        switch trick {
        case .sing:
            CuteAudio.shared.singSong()
            postThought("La la laa~ ♪", duration: 3.6)
            trainStat(.charm, by: 1)
        case .spin:
            CuteAudio.shared.happyChirp()
            postThought("Wheee! Watch me spin!", duration: 2.8)
            trainStat(.bounce, by: 1)
        case .sniff:
            CuteAudio.shared.happyChirp()
            postThought("Sniff sniff... I smell treasure!", duration: 3.5)
        case .boing:
            CuteAudio.shared.poke()
            postThought("Squish... BOING!!", duration: 2.8)
            trainStat(.bounce, by: 1)
        case .zoom:
            CuteAudio.shared.giggle(proximity: 1.0)
            postThought("ZOOMIES!! Catch me!", duration: 3.2)
            trainStat(.speed, by: 1)
        }
        creature.happiness = clamp(creature.happiness + 0.06)
        creature.points += 5
        progress.tricksDone += 1
        dirty = true
        goal(.trick)
        gainXP(10)
        if let engine = view?.engine {
            pushNeeds(engine)
            pushStats(engine)
        }
        lightHaptic?.impactOccurred()
        saveProgress()
    }

    /// Starts one of the 4 mini-games.
    func start(_ game: MiniGame) {
        guard creature != nil, view?.engine != nil else { return }
        showTricks = false
        results = nil
        popups.removeAll()
        thought = nil
        score = 0
        combo = 0
        ballRally = 0
        seekRound = 0
        seekPhase = 0
        seekLookSeconds = 0
        fishLastCatch = ""
        switch game {
        case .rush:
            clock = 45
            seekRounds = 1
            send(Int32(SYM_ACTION_RUSH))
        case .seek:
            clock = 4
            seekRounds = 3
            send(Int32(SYM_ACTION_SEEK))
        case .flutter:
            clock = 40
            seekRounds = 1
            send(Int32(SYM_ACTION_FLUTTER))
        case .fish:
            clock = 0
            seekRound = 1
            seekRounds = 5
            send(Int32(SYM_ACTION_FISH))
        }
        activeGame = game
        CuteAudio.shared.happyChirp()
        lightHaptic?.impactOccurred()
    }

    func stopGame() {
        send(Int32(SYM_ACTION_STOP_GAME))
        activeGame = nil
        popups.removeAll()
        CuteAudio.shared.uiTap()
    }

    func closeResults() {
        results = nil
        CuteAudio.shared.uiTap()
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
        let hour = Float(Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600)
        sym_engine_set_clock(engine, hour)
        CuteAudio.shared.setEnvironment(
            hour: hour,
            sleeping: isSleeping,
            hasCampfire: progress.has(.campfire),
            hasChimes: progress.has(.windChimes)
        )
    }

    private func pushHat(_ engine: OpaquePointer) {
        sym_engine_set_accessory(engine, Int32(creature == nil ? 0 : progress.wornHat))
    }

    private func pushAppearance(_ engine: OpaquePointer) {
        if creature == nil {
            sym_engine_set_appearance(engine, 0, 0)
            return
        }
        sym_engine_set_appearance(engine, Int32(progress.wornPattern), Int32(progress.stage.rawValue))
    }

    private func pushStats(_ engine: OpaquePointer) {
        guard let creature else {
            sym_engine_set_stats(engine, 1, 1, 1)
            return
        }
        let speedM = Float(min(1.48, 0.95 + Double(max(creature.speed - 10, 0)) * 0.015))
        let bounceM = Float(min(1.45, 0.96 + Double(max(creature.strength - 10, 0)) * 0.015))
        let charmM = Float(min(1.65, 1.0 + Double(max(creature.vitality - 10, 0)) * 0.02))
        sym_engine_set_stats(engine, speedM, bounceM, charmM)
    }

    private func pushDecor(_ engine: OpaquePointer) {
        sym_engine_set_decor(engine, creature == nil ? 0 : progress.builtDecor)
    }

    private enum StatKind { case speed, bounce, charm }

    private func trainStat(_ stat: StatKind, by amount: Int) {
        guard let creature else { return }
        switch stat {
        case .speed: creature.speed = min(50, creature.speed + amount)
        case .bounce: creature.strength = min(50, creature.strength + amount)
        case .charm: creature.vitality = min(50, creature.vitality + amount)
        }
        dirty = true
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
            if activeGame == nil, !isSleeping {
                postThought(pokeQuip(), duration: 3.0)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SPLASH)) {
            lightHaptic?.impactOccurred()
            CuteAudio.shared.splash()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_BALL_THROW)) {
            lightHaptic?.impactOccurred(intensity: 0.5)
            CuteAudio.shared.ballThrow()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_DIG)) {
            lightHaptic?.impactOccurred(intensity: 0.7)
            CuteAudio.shared.dig()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_HOP)),
           !GameModel.has(events, UInt32(SYM_EVENT_POKED)),
           !GameModel.has(events, UInt32(SYM_EVENT_FORAGED)),
           !GameModel.has(events, UInt32(SYM_EVENT_CRITTER)),
           now - lastHopAudio > 0.25 {
            lastHopAudio = now
            CuteAudio.shared.hop()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)), now - lastPetHaptic > 0.12 {
            lastPetHaptic = now
            softHaptic?.impactOccurred(intensity: 0.7)
            CuteAudio.shared.petPurr()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_GIGGLE)) {
            var state = SymPlayState()
            sym_engine_play_state(engine, &state)
            let prox = activeGame == .seek ? state.hint_proximity : 1.0
            CuteAudio.shared.giggle(proximity: prox)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SLEPT)), !isSleeping {
            isSleeping = true
            CuteAudio.shared.yawn()
            pushClock(engine)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_WOKE)), isSleeping {
            isSleeping = false
            CuteAudio.shared.wake()
            pushClock(engine)
        }

        guard let creature else { return }
        var needsChanged = false

        if GameModel.has(events, UInt32(SYM_EVENT_ATE)) {
            creature.hunger = clamp(creature.hunger + 0.25)
            creature.happiness = clamp(creature.happiness + 0.06)
            creature.points += 10
            needsChanged = true
            CuteAudio.shared.nom()
            goal(.feed)
            gainXP(10)
            postThought("Yummy!! So sweet!", duration: 2.8)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)) {
            creature.happiness = clamp(creature.happiness + 0.035)
            creature.points += 2
            needsChanged = true
            goal(.pet)
            gainXP(2)
            if Int.random(in: 0..<5) == 0 {
                trainStat(.charm, by: 1)
                pushStats(engine)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PLAYED)) {
            var state = SymPlayState()
            sym_engine_play_state(engine, &state)
            let rally = max(1, Int(state.rally))
            ballRally = rally
            if rally > progress.bestRally { progress.bestRally = rally }
            let bonus = min(20, 4 + rally * 2)
            creature.happiness = clamp(creature.happiness + 0.12)
            creature.energy = clamp(creature.energy - 0.04)
            creature.points += bonus
            needsChanged = true
            CuteAudio.shared.ballKick(rally: rally)
            lightHaptic?.impactOccurred(intensity: 0.75)
            let pt = CGPoint(x: CGFloat(state.bubble_x), y: CGFloat(state.bubble_y))
            addPopup(rally >= 2 ? "Fetch x\(rally)! +\(bonus)" : "+\(bonus)", kind: rally >= 4 ? .gold : .good, at: pt, visible: state.bubble_visible != 0)
            trainStat(.bounce, by: 1)
            pushStats(engine)
            goal(.ball)
            gainXP(8)
            saveProgress()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FORAGED)) {
            var state = SymPlayState()
            sym_engine_play_state(engine, &state)
            let pt = CGPoint(x: CGFloat(state.bubble_x), y: CGFloat(state.bubble_y))
            handleForageOrCritter(itemId: Int(state.last_item), at: pt, visible: state.bubble_visible != 0, isForage: true, engine: engine)
            needsChanged = true
        }
        if GameModel.has(events, UInt32(SYM_EVENT_CRITTER)), activeGame == nil {
            var state = SymPlayState()
            sym_engine_play_state(engine, &state)
            let pt = CGPoint(x: CGFloat(state.bubble_x), y: CGFloat(state.bubble_y))
            handleForageOrCritter(itemId: Int(state.last_item), at: pt, visible: state.bubble_visible != 0, isForage: false, engine: engine)
            needsChanged = true
        }
        if GameModel.has(events, UInt32(SYM_EVENT_CAUGHT)) {
            creature.hunger = clamp(creature.hunger + 0.015)
            creature.happiness = clamp(creature.happiness + 0.015)
            needsChanged = true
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

    private func handleForageOrCritter(itemId: Int, at point: CGPoint, visible: Bool, isForage: Bool, engine: OpaquePointer) {
        guard let creature else { return }
        let item = DiscoveryItem.byID(itemId)
        let isNew = recordDiscovery(itemId)
        let stars = (item?.stars ?? 15) + (isNew ? 25 : 0)
        creature.points += stars
        creature.happiness = clamp(creature.happiness + 0.08)
        if isForage {
            progress.totalForaged += 1
            goal(.forage)
        } else {
            goal(.flutterCatch)
        }
        if item?.rare == true { goal(.gold) }
        trainStat(.charm, by: 1)
        pushStats(engine)

        let rare = item?.rare == true || isNew
        CuteAudio.shared.discoveryFanfare(rare: rare)
        if rare {
            noticeHaptic.notificationOccurred(.success)
        } else {
            lightHaptic?.impactOccurred(intensity: 0.85)
        }
        let label = item?.name ?? "Island Find"
        addPopup(isNew ? "NEW! \(label)" : "+\(stars)★ \(label)", kind: rare ? .gold : .good, at: point, visible: visible)
        if isNew {
            show(Banner(title: "Discovered \(label)!", subtitle: "Added to Field Guide (+\(stars)★)", symbol: item?.symbol ?? "sparkles"))
            postThought("Look what I found!! A \(label)!", duration: 4.0)
        }
        gainXP(isNew ? 28 : 12)
        saveProgress()
    }

    @discardableResult
    private func recordDiscovery(_ itemId: Int) -> Bool {
        let prev = progress.discoveries[itemId] ?? 0
        progress.discoveries[itemId] = prev + 1
        return prev == 0
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private func secondTick(_ engine: OpaquePointer, now: CFTimeInterval) {
        let sleeping = sym_engine_is_sleeping(engine) != 0
        if sleeping != isSleeping {
            isSleeping = sleeping
            pushClock(engine)
        }
        if showFPS {
            fps = sym_engine_fps(engine)
        }
        guard let creature else { return }

        decayLive(creature)
        pushNeeds(engine)

        // Occasional cozy ambient thought bubble while relaxing in free roam
        if activeGame == nil, results == nil, thought == nil, now - lastThoughtAt >= 26 {
            lastThoughtAt = now
            postThought(randomThought(), duration: 5.0)
        }

        if dirty, now - lastSave >= 10 {
            save()
        }
    }

    private func decayLive(_ creature: Creature) {
        let date = Date.now
        let elapsed = date.timeIntervalSince(creature.lastUpdated)
        guard elapsed > 0 else { return }
        if elapsed > 5 {
            creature.applyBackgroundDecay()
            dirty = true
            return
        }
        creature.hunger = clamp(creature.hunger - elapsed / Creature.hungerLifespan)
        let joySlowdown = progress.has(.windChimes) ? 0.6 : 1.0
        creature.happiness = clamp(creature.happiness - (elapsed / Creature.happinessLifespan) * joySlowdown)
        if isSleeping {
            let sleepRate = progress.has(.nestCanopy) ? 900.0 : 1800.0
            creature.energy = clamp(creature.energy + elapsed / sleepRate)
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
            CuteAudio.shared.catchTarget(combo: Int(state.combo), isGold: gold)
            var popupText = "+\(state.last_gain)"
            if game == .flutter {
                let isNew = recordDiscovery(Int(state.last_item))
                goal(.flutterCatch)
                if isNew, let item = DiscoveryItem.byID(Int(state.last_item)) {
                    popupText = "NEW \(item.name)! +\(state.last_gain)"
                    show(Banner(title: "Discovered \(item.name)!", subtitle: "Added to Field Guide", symbol: item.symbol))
                }
            }
            addPopup(popupText, kind: gold ? .gold : .good, at: point, visible: visible)
            if gold {
                rigidHaptic?.impactOccurred(intensity: 0.9)
                goal(.gold)
            } else {
                lightHaptic?.impactOccurred(intensity: 0.8)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SOUR)) {
            CuteAudio.shared.sour()
            addPopup("\(state.last_gain)", kind: .bad, at: point, visible: visible)
            noticeHaptic.notificationOccurred(.warning)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_MISSED)) {
            CuteAudio.shared.berryMiss()
            if combo >= 3 { softHaptic?.impactOccurred(intensity: 0.5) }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FOUND)) {
            CuteAudio.shared.celebrate()
            addPopup("+\(state.last_gain)", kind: .gold, at: point, visible: visible)
            noticeHaptic.notificationOccurred(.success)
            goal(.seekFind)
            if seekLookSeconds > 0, seekLookSeconds < 10 {
                goal(.seekFast)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_NIBBLE)) {
            CuteAudio.shared.fishNibble()
            softHaptic?.impactOccurred(intensity: 0.55)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_BITE)) {
            CuteAudio.shared.fishBite()
            rigidHaptic?.impactOccurred(intensity: 1.0)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_CAUGHT)) {
            let gold = GameModel.has(events, UInt32(SYM_EVENT_GOLD))
            let item = DiscoveryItem.byID(Int(state.last_item))
            let isNew = recordDiscovery(Int(state.last_item))
            fishLastCatch = item?.name ?? "Pond Catch"
            CuteAudio.shared.fishCatch(rare: gold || isNew)
            noticeHaptic.notificationOccurred(.success)
            addPopup(isNew ? "NEW! \(fishLastCatch) +\(state.last_gain)" : "\(fishLastCatch)! +\(state.last_gain)",
                     kind: (gold || isNew) ? .gold : .good, at: point, visible: visible)
            goal(.fishCatch)
            if gold { goal(.gold) }
            if isNew, let item {
                show(Banner(title: "Caught \(item.name)!", subtitle: "New entry in Field Guide", symbol: item.symbol))
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FISH_MISS)) {
            CuteAudio.shared.fishMiss()
            noticeHaptic.notificationOccurred(.warning)
            addPopup("Slip!", kind: .bad, at: point, visible: visible)
        }

        if GameModel.has(events, UInt32(SYM_EVENT_GAME_OVER)) {
            finish(game, state: state, engine: engine)
            return
        }
        if state.game == 0 {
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
            if seekRound != Int(state.round) { seekRound = Int(state.round) }
            if seekRounds != Int(state.rounds) { seekRounds = Int(state.rounds) }
            if seekPhase != Int(state.phase) { seekPhase = Int(state.phase) }
        case .rush, .flutter:
            let shown = max(0, Int(state.time_left.rounded(.up)))
            if clock != shown { clock = shown }
        }
    }

    private func addPopup(_ text: String, kind: ScorePopup.Kind, at point: CGPoint, visible: Bool) {
        let place: CGPoint
        if visible, let view, point.x.isFinite, point.y.isFinite {
            place = CGPoint(x: min(max(point.x, 60), view.bounds.width - 60),
                            y: min(max(point.y, 90), view.bounds.height - 80))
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
            try? await Task.sleep(for: .seconds(1.3))
            self?.popups.removeAll { $0.id == id }
        }
    }

    private func finish(_ game: MiniGame, state: SymPlayState, engine: OpaquePointer) {
        activeGame = nil
        popups.removeAll()
        let total = max(0, Int(state.score))
        score = total

        let previousBest = progress.bestScore(for: game)
        let newBest = total > previousBest
        let stars: Int
        let xp: Int
        switch game {
        case .rush:
            if newBest { progress.bestRush = total }
            stars = 8 + total
            xp = 24 + total
            goal(.rushPlay)
            goal(.rushScore, amount: total)
            goal(.combo, amount: Int(state.best_combo))
            trainStat(.speed, by: 2)
        case .seek:
            if newBest { progress.bestSeek = total }
            stars = 10 + total / 4
            xp = 24 + total / 3
            trainStat(.charm, by: 2)
        case .flutter:
            if newBest { progress.bestFlutter = total }
            stars = 10 + total
            xp = 24 + total
            goal(.combo, amount: Int(state.best_combo))
            trainStat(.speed, by: 1)
            trainStat(.bounce, by: 2)
        case .fish:
            if newBest { progress.bestFish = total }
            let dockBonus = progress.has(.dock) ? 1.25 : 1.0
            stars = Int(Double(10 + total / 3) * dockBonus)
            xp = 24 + total / 3
            trainStat(.charm, by: 2)
        }
        progress.gamesPlayed += 1

        if let creature {
            creature.points += stars
            creature.happiness = clamp(creature.happiness + 0.22)
            creature.energy = clamp(creature.energy - 0.07)
            creature.lastUpdated = .now
            dirty = true
            pushNeeds(engine)
            pushStats(engine)
        }
        results = GameResult(game: game, score: total, best: max(total, previousBest), newBest: newBest && previousBest > 0,
                             stars: stars, xp: xp, caught: Int(state.caught), bestCombo: Int(state.best_combo),
                             rounds: Int(state.rounds))
        CuteAudio.shared.celebrate()
        noticeHaptic.notificationOccurred(.success)
        gainXP(xp)
        saveProgress()
    }

    // MARK: - Progress, Wardrobe & Island Builder

    private func loadProgress() {
        guard let creature else {
            progress = PlayerProgress()
            return
        }
        progress = PlayerProgress.load(for: creature.id)
        if !progress.ownedPatterns.contains(0) {
            progress.ownedPatterns.append(0)
        }
        checkIn()
    }

    private func checkIn() {
        guard let creature else { return }
        let bonus = progress.checkIn()
        if bonus > 0 {
            creature.points += bonus
            dirty = true
            if progress.streak > 1 {
                show(Banner(title: "Day \(progress.streak) in a row!", subtitle: "+\(bonus) stars for coming back", symbol: "flame.fill"))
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
            CuteAudio.shared.coinClink()
            noticeHaptic.notificationOccurred(.success)
            show(Banner(title: "Goal done!", subtitle: "Claim your stars in Goals", symbol: "checkmark.seal.fill"))
        }
        saveProgress()
    }

    private func gainXP(_ amount: Int) {
        guard creature != nil, amount > 0 else { return }
        let before = progress.level
        let stageBefore = progress.stage
        progress.xp += amount
        let after = progress.level
        let stageAfter = progress.stage
        if after > before {
            let unlocked = Hat.allCases.filter { $0.level > before && $0.level <= after }
            let subtitle: String
            if stageAfter != stageBefore {
                subtitle = "\(creature?.name ?? "Bubble") evolved into \(stageAfter.title)!"
            } else if !unlocked.isEmpty {
                subtitle = "Unlocked: " + unlocked.map(\.title).joined(separator: ", ")
            } else {
                subtitle = "\(creature?.name ?? "Bubble") is growing stronger!"
            }
            show(Banner(title: "Level \(after)!", subtitle: subtitle, symbol: "sparkles"))
            send(Int32(SYM_ACTION_CELEBRATE))
            if let engine = view?.engine { pushAppearance(engine) }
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
        CuteAudio.shared.coinClink()
        wear(hat)
        noticeHaptic.notificationOccurred(.success)
    }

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

    func buy(_ pattern: BodyPattern) {
        guard let creature, progress.level >= pattern.level, creature.points >= pattern.price,
              !progress.ownedPatterns.contains(pattern.rawValue) else { return }
        creature.points -= pattern.price
        dirty = true
        progress.ownedPatterns.append(pattern.rawValue)
        CuteAudio.shared.coinClink()
        wear(pattern)
        noticeHaptic.notificationOccurred(.success)
    }

    func wear(_ pattern: BodyPattern) {
        guard progress.ownedPatterns.contains(pattern.rawValue) else { return }
        progress.wornPattern = pattern.rawValue
        creature?.pattern = pattern.creaturePattern
        dirty = true
        saveProgress()
        CuteAudio.shared.happyChirp()
        if let engine = view?.engine {
            pushAppearance(engine)
            sym_engine_action(engine, Int32(SYM_ACTION_CELEBRATE))
        }
    }

    func changePalette(_ palette: CreaturePalette) {
        guard let creature else { return }
        creature.hue = palette.hue
        creature.hue2 = palette.hue2
        creature.hue3 = palette.hue3
        dirty = true
        CuteAudio.shared.uiTap()
        if let engine = view?.engine {
            pushCreature(engine)
        }
    }

    func build(_ landmark: IslandLandmark) {
        guard let creature, progress.level >= landmark.level, creature.points >= landmark.price,
              !progress.has(landmark) else { return }
        creature.points -= landmark.price
        progress.builtDecor |= landmark.rawValue
        dirty = true
        saveProgress()
        if let engine = view?.engine {
            pushDecor(engine)
            pushClock(engine)
            sym_engine_action(engine, Int32(SYM_ACTION_CELEBRATE))
        }
        CuteAudio.shared.celebrate()
        noticeHaptic.notificationOccurred(.success)
        show(Banner(title: "Built \(landmark.title)!", subtitle: "Look around your island!", symbol: landmark.symbol))
        postThought("Whoa!! I love our new \(landmark.title)!", duration: 4.5)
        gainXP(35)
    }

    // MARK: - Living Personality Thoughts

    private func pokeQuip() -> String {
        let quips = [
            "Hehe, that tickles!",
            "Boop! *squish*",
            "Meep!!",
            "Bouncy jelly reporting in!",
            "Again! Again!",
        ]
        return quips.randomElement() ?? "Hehe!"
    }

    private func randomThought() -> String {
        guard let creature else { return "" }
        if isSleeping { return "Zzz... dreaming of golden berries..." }
        if creature.hunger < 0.35 { return "My jelly tummy is rumbling..." }
        if creature.energy < 0.3 { return "Getting a little snoozy..." }
        if creature.happiness < 0.35 { return "Will you pet me or play a game?" }
        var pool: [String] = [
            "Tap those shiny spots on the ground!",
            "Try the Sniff trick to find buried treasure!",
            "Want to go Pond Fishing together?",
        ]
        if progress.has(.campfire) { pool.append("The campfire smells so cozy~") }
        if progress.has(.windChimes) { pool.append("Listen to our wind chimes ♪") }
        if progress.has(.flowerArch) { pool.append("Pink petals are floating everywhere!") }
        switch creature.personality ?? .curious {
        case .curious:
            pool += ["Ooh, what's hiding behind that bush?", "Let's chase butterflies!"]
        case .philosophical:
            pool += ["Do butterflies dream of meadow berries?", "The sky is extra pretty today."]
        case .cynical:
            pool += ["Those sour berries are suspicious...", "I suppose a snack wouldn't hurt."]
        case .joyous:
            pool += ["Best island ever!!", "Can I sing you a little song? ♪"]
        case .sleepy:
            pool += ["Soft moss feels like a cloud...", "Nap time soon? Or berry time?"]
        }
        return pool.randomElement() ?? "Happy to see you!"
    }

    private func postThought(_ text: String, duration: Double) {
        thoughtToken += 1
        let token = thoughtToken
        thought = text
        creature?.currentThought = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.thoughtToken == token else { return }
            self.thought = nil
        }
    }

    private func show(_ next: Banner) {
        bannerToken += 1
        let token = bannerToken
        banner = next
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.4))
            guard let self, self.bannerToken == token else { return }
            self.banner = nil
        }
    }

    // MARK: - App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            CuteAudio.shared.setActive(true)
            if let creature {
                creature.applyBackgroundDecay()
                dirty = true
                NotificationService.shared.cancelAllNotifications()
                checkIn()
            }
            if let engine = view?.engine {
                pushAllState(engine)
                pushClock(engine)
                lastClockPush = CACurrentMediaTime()
            }
        case .background:
            CuteAudio.shared.setActive(false)
            guard let creature else { return }
            decayLive(creature)
            save()
            NotificationService.shared.scheduleReminders(for: creature)
        default:
            break
        }
    }
}

/// A "+5" or "NEW! Starlight Shard" that floats up from Bubble.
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

/// A short note at the top of the screen (level up, discovery, landmark built, goal done).
struct Banner: Equatable {
    let title: String
    let subtitle: String
    let symbol: String
}
