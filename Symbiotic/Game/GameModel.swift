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
        }
        if let engine = view?.engine {
            pushCreature(engine)
            pushNeeds(engine)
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
        let now = CACurrentMediaTime()
        lastSecondTick = now
        lastClockPush = now
    }

    // MARK: - Actions

    func feed() { send(Int32(SYM_ACTION_FEED)) }
    func play() { send(Int32(SYM_ACTION_PLAY)) }
    func rest() { send(Int32(SYM_ACTION_REST)) }
    func wake() { send(Int32(SYM_ACTION_WAKE)) }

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
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PETTED)) {
            creature.happiness = clamp(creature.happiness + 0.03)
            creature.points += 2
            needsChanged = true
        }
        if GameModel.has(events, UInt32(SYM_EVENT_PLAYED)) {
            creature.happiness = clamp(creature.happiness + 0.12)
            creature.energy = clamp(creature.energy - 0.06)
            creature.points += 15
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

    // MARK: - App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if let creature {
                creature.applyBackgroundDecay()
                dirty = true
                NotificationService.shared.cancelAllNotifications()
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
