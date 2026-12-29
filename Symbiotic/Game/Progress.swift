import Foundation

/// The four mini-games.
enum MiniGame: Int, Codable, CaseIterable, Identifiable {
    case rush = 1
    case seek = 2
    case flutter = 3
    case fish = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .rush: return "Berry Rush"
        case .seek: return "Hide and Seek"
        case .flutter: return "Butterfly Flutter"
        case .fish: return "Pond Fishing"
        }
    }

    var blurb: String {
        switch self {
        case .rush: return "Berries rain down for 45 seconds. Tap the ground to send Bubble after them. Gold ones are worth 5, sour purple ones cost 3."
        case .seek: return "Bubble hides behind a bush or rock while you count. Listen for his giggles, look around the island, and tap him."
        case .flutter: return "Bright meadow butterflies dance above the grass for 38 seconds. Tap butterflies or the ground to dash and catch combos."
        case .fish: return "Five cozy casts at the meadow pond. Watch the bobber, wait for the big splash, and tap right on the bite to reel in a catch."
        }
    }

    var symbol: String {
        switch self {
        case .rush: return "cloud.rain.fill"
        case .seek: return "eye.fill"
        case .flutter: return "sparkles"
        case .fish: return "fish.fill"
        }
    }

    var hue: Double {
        switch self {
        case .rush: return 0.96
        case .seek: return 0.42
        case .flutter: return 0.78
        case .fish: return 0.56
        }
    }
}

/// Things Bubble can wear. The raw value is the engine's accessory id.
enum Hat: Int, Codable, CaseIterable, Identifiable {
    case sprout = 1
    case daisy = 2
    case bow = 3
    case partyHat = 4
    case crown = 5
    case wizard = 6
    case halo = 7
    case mushroom = 8

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .sprout: return "Sprout"
        case .daisy: return "Daisy"
        case .bow: return "Bow"
        case .partyHat: return "Party Hat"
        case .crown: return "Crown"
        case .wizard: return "Wizard Hat"
        case .halo: return "Angel Halo"
        case .mushroom: return "Mushroom"
        }
    }

    var symbol: String {
        switch self {
        case .sprout: return "leaf.fill"
        case .daisy: return "camera.macro"
        case .bow: return "gift.fill"
        case .partyHat: return "party.popper.fill"
        case .crown: return "crown.fill"
        case .wizard: return "wand.and.stars"
        case .halo: return "sun.max.fill"
        case .mushroom: return "umbrella.fill"
        }
    }

    var level: Int {
        switch self {
        case .sprout: return 2
        case .daisy: return 3
        case .bow: return 5
        case .partyHat: return 7
        case .crown: return 10
        case .wizard: return 4
        case .halo: return 8
        case .mushroom: return 6
        }
    }

    var price: Int {
        switch self {
        case .sprout: return 40
        case .daisy: return 100
        case .bow: return 200
        case .partyHat: return 350
        case .crown: return 700
        case .wizard: return 160
        case .halo: return 500
        case .mushroom: return 260
        }
    }
}

/// Interactive tricks Bubble can perform on cue.
enum Trick: Int, CaseIterable, Identifiable {
    case spin = 1
    case sing = 2
    case sniff = 3
    case boing = 4
    case zoom = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .spin: return "Spin"
        case .sing: return "Sing"
        case .sniff: return "Sniff"
        case .boing: return "Boing"
        case .zoom: return "Zoomies"
        }
    }

    var symbol: String {
        switch self {
        case .spin: return "arrow.trianglehead.2.clockwise"
        case .sing: return "music.note"
        case .sniff: return "magnifyingglass"
        case .boing: return "arrow.up.circle.fill"
        case .zoom: return "hare.fill"
        }
    }

    var engineAction: Int32 {
        switch self {
        case .spin: return Int32(SYM_ACTION_TRICK_SPIN)
        case .sing: return Int32(SYM_ACTION_TRICK_SING)
        case .sniff: return Int32(SYM_ACTION_TRICK_SNIFF)
        case .boing: return Int32(SYM_ACTION_TRICK_BOING)
        case .zoom: return Int32(SYM_ACTION_TRICK_ZOOM)
        }
    }
}

/// Trainable companion stats raised by active care and mini-games.
enum StatKind: String, CaseIterable, Identifiable {
    case speed, bounce, charm
    var id: String { rawValue }

    var title: String {
        switch self {
        case .speed: return "Speed"
        case .bounce: return "Bounce"
        case .charm: return "Charm"
        }
    }

    var symbol: String {
        switch self {
        case .speed: return "bolt.fill"
        case .bounce: return "arrow.up.forward.circle.fill"
        case .charm: return "sparkles"
        }
    }

    var detail: String {
        switch self {
        case .speed: return "Faster dash in games and zoomies"
        case .bounce: return "Higher hops and super boings"
        case .charm: return "Bonus stars from foraging and tricks"
        }
    }
}

/// Six buildable 3D landmarks permanently rendered on the island.
enum IslandLandmark: Int, Codable, CaseIterable, Identifiable {
    case campfire = 1
    case lanterns = 2
    case dock = 4
    case arch = 8
    case canopy = 16
    case chimes = 32

    var id: Int { rawValue }
    var bit: UInt32 { UInt32(rawValue) }

    var title: String {
        switch self {
        case .campfire: return "Cozy Campfire"
        case .lanterns: return "Path Lanterns"
        case .dock: return "Pond Dock"
        case .arch: return "Blossom Arch"
        case .canopy: return "Starry Canopy"
        case .chimes: return "Wind Chimes"
        }
    }

    var symbol: String {
        switch self {
        case .campfire: return "flame.fill"
        case .lanterns: return "lamp.floor.fill"
        case .dock: return "water.waves"
        case .arch: return "camera.macro"
        case .canopy: return "sparkles"
        case .chimes: return "music.note.list"
        }
    }

    var price: Int {
        switch self {
        case .campfire: return 60
        case .lanterns: return 90
        case .dock: return 120
        case .arch: return 150
        case .canopy: return 220
        case .chimes: return 280
        }
    }

    var perk: String {
        switch self {
        case .campfire: return "Warm crackling embers beside the nest"
        case .lanterns: return "Four glowing lanterns lining the pond path"
        case .dock: return "+25% stars from Pond Fishing"
        case .arch: return "Drifting pink petals across the meadow"
        case .canopy: return "2x faster energy recovery while resting"
        case .chimes: return "Gentle chimes & slower joy decay"
        }
    }
}

/// 21 discoverable treasures, forageables, critters, and pond fish in the Field Guide.
struct DiscoveryItem: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case forage = "Forage"
        case critters = "Critters"
        case pond = "Pond Catch"
        case treasures = "Buried Treasures"
    }

    let id: Int
    let name: String
    let category: Category
    let symbol: String
    let stars: Int
    let rare: Bool

    static let all: [DiscoveryItem] = [
        DiscoveryItem(id: 1, name: "Rose Seashell", category: .forage, symbol: "shell.fill", stars: 10, rare: false),
        DiscoveryItem(id: 2, name: "Tidepool Pearl", category: .forage, symbol: "circle.hexagongrid.fill", stars: 18, rare: true),
        DiscoveryItem(id: 3, name: "Glow Shroom", category: .forage, symbol: "lightbulb.fill", stars: 12, rare: false),
        DiscoveryItem(id: 4, name: "Mooncap Cap", category: .forage, symbol: "moon.stars.fill", stars: 20, rare: true),
        DiscoveryItem(id: 5, name: "Star Clover", category: .forage, symbol: "leaf.fill", stars: 12, rare: false),
        DiscoveryItem(id: 6, name: "Sunbeam Petal", category: .forage, symbol: "sun.max.fill", stars: 16, rare: false),
        DiscoveryItem(id: 7, name: "Golden Acorn", category: .forage, symbol: "seal.fill", stars: 15, rare: false),
        DiscoveryItem(id: 8, name: "Pine Amber", category: .forage, symbol: "drop.fill", stars: 18, rare: false),
        DiscoveryItem(id: 9, name: "Rainbow Pebble", category: .forage, symbol: "circle.fill", stars: 22, rare: true),

        DiscoveryItem(id: 10, name: "Peach Flutter", category: .critters, symbol: "ladybug.fill", stars: 12, rare: false),
        DiscoveryItem(id: 11, name: "Sky Morpho", category: .critters, symbol: "wind", stars: 15, rare: false),
        DiscoveryItem(id: 12, name: "Sun Monarch", category: .critters, symbol: "sparkles", stars: 25, rare: true),
        DiscoveryItem(id: 13, name: "Meadow Firefly", category: .critters, symbol: "sparkle", stars: 18, rare: false),

        DiscoveryItem(id: 14, name: "Sunbeam Minnow", category: .pond, symbol: "fish.fill", stars: 12, rare: false),
        DiscoveryItem(id: 15, name: "Berry Koi", category: .pond, symbol: "fish.circle.fill", stars: 18, rare: false),
        DiscoveryItem(id: 16, name: "Ribbon Guppy", category: .pond, symbol: "water.waves", stars: 20, rare: false),
        DiscoveryItem(id: 17, name: "Jelly Tadpole", category: .pond, symbol: "drop.circle.fill", stars: 22, rare: false),
        DiscoveryItem(id: 18, name: "Starlight Koi", category: .pond, symbol: "star.circle.fill", stars: 40, rare: true),

        DiscoveryItem(id: 19, name: "Glass Marble", category: .treasures, symbol: "circle.inset.filled", stars: 24, rare: false),
        DiscoveryItem(id: 20, name: "Starry Fossil", category: .treasures, symbol: "fossil.shell.fill", stars: 32, rare: true),
        DiscoveryItem(id: 21, name: "Sunken Crown Coin", category: .treasures, symbol: "crown.fill", stars: 45, rare: true),
    ]

    static func byID(_ id: Int) -> DiscoveryItem? {
        all.first { $0.id == id }
    }
}

/// A goal for today.
enum GoalKind: String, Codable, CaseIterable {
    case feed, pet, ball, rushPlay, rushScore, gold, combo, seekFind, seekFast, flutterPlay, fishCatch, forage, trick

    func target() -> Int {
        switch self {
        case .feed: return 3
        case .pet: return 15
        case .ball: return 6
        case .rushPlay: return 2
        case .rushScore: return 30
        case .gold: return 3
        case .combo: return 10
        case .seekFind: return 3
        case .seekFast: return 1
        case .flutterPlay: return 1
        case .fishCatch: return 3
        case .forage: return 3
        case .trick: return 3
        }
    }

    func title(_ target: Int) -> String {
        switch self {
        case .feed: return "Feed Bubble \(target) times"
        case .pet: return "Pet Bubble \(target) times"
        case .ball: return "Bump the ball \(target) times"
        case .rushPlay: return "Play Berry Rush \(target) times"
        case .rushScore: return "Score \(target) in one Berry Rush"
        case .gold: return "Catch \(target) golden prizes"
        case .combo: return "Get a streak of \(target)"
        case .seekFind: return "Find Bubble \(target) times"
        case .seekFast: return "Find Bubble in under 10 seconds"
        case .flutterPlay: return "Play Butterfly Flutter"
        case .fishCatch: return "Catch \(target) pond fish"
        case .forage: return "Forage \(target) island finds"
        case .trick: return "Do \(target) tricks with Bubble"
        }
    }

    var symbol: String {
        switch self {
        case .feed: return "leaf.fill"
        case .pet: return "hand.raised.fill"
        case .ball: return "circle.circle.fill"
        case .rushPlay, .rushScore: return "cloud.rain.fill"
        case .gold: return "star.circle.fill"
        case .combo: return "flame.fill"
        case .seekFind, .seekFast: return "eye.fill"
        case .flutterPlay: return "sparkles"
        case .fishCatch: return "fish.fill"
        case .forage: return "magnifyingglass"
        case .trick: return "music.note"
        }
    }

    /// Goals that are "best in one go" rather than counted up.
    var isBest: Bool {
        switch self {
        case .rushScore, .combo: return true
        default: return false
        }
    }
}

struct DailyGoal: Codable, Identifiable, Equatable {
    var kind: GoalKind
    var target: Int
    var progress: Int = 0
    var claimed: Bool = false

    var id: String { kind.rawValue }
    var done: Bool { progress >= target }
    var title: String { kind.title(target) }
    var stars: Int { 30 }
    var xp: Int { 40 }
}

/// Everything game-like about one creature: level, streak, best scores, hats, landmarks, stats, discoveries, today's goals.
/// Kept in UserDefaults by creature id, so the SwiftData store from earlier builds is untouched.
struct PlayerProgress: Codable, Equatable {
    var xp: Int = 0
    var streak: Int = 0
    var lastPlayDay: String = ""
    var bestRush: Int = 0
    var bestSeek: Int = 0
    var bestFlutter: Int = 0
    var bestFish: Int = 0
    var bestRally: Int = 0
    var gamesPlayed: Int = 0
    var ownedHats: [Int] = []
    var wornHat: Int = 0
    var goalsDay: String = ""
    var goals: [DailyGoal] = []
    var builtLandmarks: UInt32 = 0
    var discoveries: [Int] = []
    var tricksDone: Int = 0
    var foragesDone: Int = 0
    var speedStat: Int = 0
    var bounceStat: Int = 0
    var charmStat: Int = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        xp = try c.decodeIfPresent(Int.self, forKey: .xp) ?? 0
        streak = try c.decodeIfPresent(Int.self, forKey: .streak) ?? 0
        lastPlayDay = try c.decodeIfPresent(String.self, forKey: .lastPlayDay) ?? ""
        bestRush = try c.decodeIfPresent(Int.self, forKey: .bestRush) ?? 0
        bestSeek = try c.decodeIfPresent(Int.self, forKey: .bestSeek) ?? 0
        bestFlutter = try c.decodeIfPresent(Int.self, forKey: .bestFlutter) ?? 0
        bestFish = try c.decodeIfPresent(Int.self, forKey: .bestFish) ?? 0
        bestRally = try c.decodeIfPresent(Int.self, forKey: .bestRally) ?? 0
        gamesPlayed = try c.decodeIfPresent(Int.self, forKey: .gamesPlayed) ?? 0
        ownedHats = try c.decodeIfPresent([Int].self, forKey: .ownedHats) ?? []
        wornHat = try c.decodeIfPresent(Int.self, forKey: .wornHat) ?? 0
        goalsDay = try c.decodeIfPresent(String.self, forKey: .goalsDay) ?? ""
        goals = try c.decodeIfPresent([DailyGoal].self, forKey: .goals) ?? []
        builtLandmarks = try c.decodeIfPresent(UInt32.self, forKey: .builtLandmarks) ?? 0
        discoveries = try c.decodeIfPresent([Int].self, forKey: .discoveries) ?? []
        tricksDone = try c.decodeIfPresent(Int.self, forKey: .tricksDone) ?? 0
        foragesDone = try c.decodeIfPresent(Int.self, forKey: .foragesDone) ?? 0
        speedStat = try c.decodeIfPresent(Int.self, forKey: .speedStat) ?? 0
        bounceStat = try c.decodeIfPresent(Int.self, forKey: .bounceStat) ?? 0
        charmStat = try c.decodeIfPresent(Int.self, forKey: .charmStat) ?? 0
    }

    func has(_ landmark: IslandLandmark) -> Bool {
        (builtLandmarks & landmark.bit) != 0
    }

    func statValue(_ kind: StatKind) -> Int {
        switch kind {
        case .speed: return speedStat
        case .bounce: return bounceStat
        case .charm: return charmStat
        }
    }

    var speedMultiplier: Float { 1.0 + Float(min(speedStat, 100)) * 0.004 }
    var bounceMultiplier: Float { 1.0 + Float(min(bounceStat, 100)) * 0.0035 }
    var charmMultiplier: Float { 1.0 + Float(min(charmStat, 100)) * 0.005 }

    // MARK: Levels

    /// XP needed to go from `level` to the next one.
    static func xpToNext(_ level: Int) -> Int { 80 + 40 * (level - 1) }

    var level: Int {
        var level = 1
        var left = xp
        while left >= PlayerProgress.xpToNext(level) {
            left -= PlayerProgress.xpToNext(level)
            level += 1
        }
        return level
    }

    /// (xp into this level, xp this level needs)
    var levelProgress: (Int, Int) {
        var level = 1
        var left = xp
        while left >= PlayerProgress.xpToNext(level) {
            left -= PlayerProgress.xpToNext(level)
            level += 1
        }
        return (left, PlayerProgress.xpToNext(level))
    }

    // MARK: Days

    static func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Call when the app opens or comes back. Returns the streak bonus in stars if today is a new day.
    mutating func checkIn(now: Date = .now) -> Int {
        let today = PlayerProgress.dayKey(now)
        if goalsDay != today {
            goalsDay = today
            goals = PlayerProgress.goals(for: today)
        }
        if lastPlayDay == today { return 0 }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now).map(PlayerProgress.dayKey) ?? ""
        streak = (lastPlayDay == yesterday) ? streak + 1 : 1
        lastPlayDay = today
        return min(5 * streak, 50)
    }

    /// Four goals for a day, the same all day.
    static func goals(for day: String) -> [DailyGoal] {
        var seed: UInt64 = 1469598103934665603
        for byte in day.utf8 {
            seed ^= UInt64(byte)
            seed = seed &* 1099511628211
        }
        let care: [GoalKind] = [.feed, .pet, .ball, .trick]
        let explore: [GoalKind] = [.forage, .fishCatch, .flutterPlay]
        let rush: [GoalKind] = [.rushPlay, .rushScore, .gold, .combo]
        let seek: [GoalKind] = [.seekFind, .seekFast]
        let picks = [
            care[Int(seed % UInt64(care.count))],
            explore[Int((seed / 13) % UInt64(explore.count))],
            rush[Int((seed / 7) % UInt64(rush.count))],
            seek[Int((seed / 53) % UInt64(seek.count))],
        ]
        return picks.map { DailyGoal(kind: $0, target: $0.target()) }
    }

    /// Adds to (or, for "best" goals, raises) every goal of a kind. Returns true if one just completed.
    @discardableResult
    mutating func advance(_ kind: GoalKind, by amount: Int = 1) -> Bool {
        var completed = false
        for i in goals.indices where goals[i].kind == kind && !goals[i].claimed {
            let was = goals[i].done
            if kind.isBest {
                goals[i].progress = max(goals[i].progress, amount)
            } else {
                goals[i].progress += amount
            }
            goals[i].progress = min(goals[i].progress, goals[i].target)
            if !was && goals[i].done { completed = true }
        }
        return completed
    }

    var goalsReady: Int { goals.filter { $0.done && !$0.claimed }.count }

    // MARK: Storage

    static func key(for id: UUID) -> String { "progress." + id.uuidString }

    static func load(for id: UUID) -> PlayerProgress {
        guard let data = UserDefaults.standard.data(forKey: key(for: id)),
              let value = try? JSONDecoder().decode(PlayerProgress.self, from: data) else {
            return PlayerProgress()
        }
        return value
    }

    func save(for id: UUID) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: PlayerProgress.key(for: id))
        }
    }
}
