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
    var popups: [ScorePopup] = []
    var results: GameResult?
    var banner: Banner?

    /// Level, streak, goals, best scores and hats for the active creature.
    var progress = PlayerProgress()
    /// How the active creature is growing up.
    var growth = Growth()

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
        }
    }

    /// Live color preview while picking a palette on the adoption screen.
    func preview(_ palette: CreaturePalette) {
        previewPalette = palette
        if creature == nil, let engine = view?.engine {
            pushCreature(engine)
        }
    }

    private func engineReady(_ engine: OpaquePointer) {
        isSleeping = sym_engine_is_sleeping(engine) != 0
        pushCreature(engine)
        pushNeeds(engine)
        pushClock(engine)
        pushHat(engine)
        pushGrowth(engine)
        let now = CACurrentMediaTime()
        lastSecondTick = now
        lastClockPush = now
    }

    // MARK: - Actions

    func feed() { send(Int32(SYM_ACTION_FEED)) }
    func play() { send(Int32(SYM_ACTION_PLAY)) }
    func rest() { send(Int32(SYM_ACTION_REST)) }
    func wake() { send(Int32(SYM_ACTION_WAKE)) }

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
        clock = game == .rush ? 45 : 4
        activeGame = game
        send(Int32(game == .rush ? SYM_ACTION_RUSH : SYM_ACTION_SEEK))
        lightHaptic?.impactOccurred()
    }

    /// Ends the game early. Nothing is scored.
    func stopGame() {
        send(Int32(SYM_ACTION_STOP_GAME))
        activeGame = nil
        popups.removeAll()
    }

    func closeResults() {
        results = nil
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
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SPLASH)) {
            lightHaptic?.impactOccurred()
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)), now - lastPetHaptic > 0.12 {
            lastPetHaptic = now
            softHaptic?.impactOccurred(intensity: 0.7)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SLEPT)), !isSleeping {
            isSleeping = true
            grow { $0.slept += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FOUND)) {
            grow { $0.found += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_WOKE)), isSleeping {
            isSleeping = false
        }

        guard let creature else { return }
        var needsChanged = false

        if GameModel.has(events, UInt32(SYM_EVENT_ATE)) {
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
            creature.happiness = clamp(creature.happiness + 0.12)
            creature.energy = clamp(creature.energy - 0.06)
            creature.points += 15
            needsChanged = true
            goal(.ball)
            gainXP(6)
            grow { $0.played += 1 }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_CAUGHT)) {
            // every berry he catches is a little snack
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
        }
        if showFPS {
            fps = sym_engine_fps(engine)
        }
        guard let creature else { return }

        decayLive(creature)
        pushNeeds(engine)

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
        creature.hunger = clamp(creature.hunger - elapsed / Creature.hungerLifespan)
        creature.happiness = clamp(creature.happiness - elapsed / Creature.happinessLifespan)
        if isSleeping {
            creature.energy = clamp(creature.energy + elapsed / 1800)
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
            if gold {
                rigidHaptic?.impactOccurred(intensity: 0.9)
                goal(.gold)
            } else {
                lightHaptic?.impactOccurred(intensity: 0.8)
            }
        }
        if GameModel.has(events, UInt32(SYM_EVENT_SOUR)) {
            addPopup("\(state.last_gain)", kind: .bad, at: point, visible: visible)
            noticeHaptic.notificationOccurred(.warning)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_MISSED)), combo >= 3 {
            softHaptic?.impactOccurred(intensity: 0.5)
        }
        if GameModel.has(events, UInt32(SYM_EVENT_FOUND)) {
            addPopup("+\(state.last_gain)", kind: .gold, at: point, visible: visible)
            noticeHaptic.notificationOccurred(.success)
            goal(.seekFind)
            if seekLookSeconds > 0, seekLookSeconds < 10 {
                goal(.seekFast)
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
        if game == .seek {
            if seekRound != Int(state.round) { seekRound = Int(state.round) }
            if seekRounds != Int(state.rounds) { seekRounds = Int(state.rounds) }
            if seekPhase != Int(state.phase) { seekPhase = Int(state.phase) }
            if state.phase == 1 { seekLookSeconds = state.time_left }
            let shown = state.phase == 0 ? Int(state.time_left.rounded(.up)) : Int(state.time_left)
            if clock != shown { clock = shown }
        } else {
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

        let previousBest = game == .rush ? progress.bestRush : progress.bestSeek
        let newBest = total > previousBest
        let stars: Int
        let xp: Int
        switch game {
        case .rush:
            if newBest { progress.bestRush = total }
            stars = 5 + total
            xp = 20 + total
            goal(.rushPlay)
            goal(.rushScore, amount: total)
            goal(.combo, amount: Int(state.best_combo))
        case .seek:
            if newBest { progress.bestSeek = total }
            stars = 5 + total / 4
            xp = 20 + total / 3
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
        noticeHaptic.notificationOccurred(.success)
    }

    /// Puts a hat on (nil takes it off).
    func wear(_ hat: Hat?) {
        if let hat, !progress.ownedHats.contains(hat.rawValue) { return }
        progress.wornHat = hat?.rawValue ?? 0
        saveProgress()
        if let engine = view?.engine {
            pushHat(engine)
            sym_engine_action(engine, Int32(SYM_ACTION_CELEBRATE))
        }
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
    }

    private func pushHat(_ engine: OpaquePointer) {
        sym_engine_set_accessory(engine, Int32(creature == nil ? 0 : progress.wornHat))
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

    // MARK: - App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if let creature {
                creature.applyBackgroundDecay()
                dirty = true
                NotificationService.shared.cancelAllNotifications()
                checkIn()
            }
            if let engine = view?.engine {
                pushNeeds(engine)
                pushClock(engine)
                lastClockPush = CACurrentMediaTime()
            }
        case .background:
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
