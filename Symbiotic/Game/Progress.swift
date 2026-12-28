import Foundation

/// The four playable mini-games.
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
        case .seek: return "Bubble hides behind a bush or rock while you count. Follow his giggles, look around the island, and tap him."
        case .flutter: return "Magical butterflies swoop across the meadow for 40 seconds! Tap under them to dash & leap. Golden swallowtails score 5x!"
        case .fish: return "Cast a bobber into the pond for 5 tries. Listen for little nibbles, then tap fast when the bobber plunges with a splash!"
        }
    }

    var symbol: String {
        switch self {
        case .rush: return "cloud.rain.fill"
        case .seek: return "eye.fill"
        case .flutter: return "sparkles"
        case .fish: return "drop.fill"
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

    var trainsStat: String {
        switch self {
        case .rush: return "Trains Speed"
        case .seek: return "Trains Charm"
        case .flutter: return "Trains Speed & Bounce"
        case .fish: return "Trains Charm & Field Guide"
        }
    }
}

/// Things Bubble can wear. The raw value is the engine's accessory id (1..8).
enum Hat: Int, Codable, CaseIterable, Identifiable {
    case sprout = 1
    case daisy = 2
    case bow = 3
    case partyHat = 4
    case beret = 8
    case wizardHat = 6
    case halo = 7
    case crown = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .sprout: return "Sprout"
        case .daisy: return "Daisy"
        case .bow: return "Bow"
        case .partyHat: return "Party Hat"
        case .beret: return "Toadstool"
        case .wizardHat: return "Wizard"
        case .halo: return "Angel Halo"
        case .crown: return "Crown"
        }
    }

    var symbol: String {
        switch self {
        case .sprout: return "leaf.fill"
        case .daisy: return "camera.macro"
        case .bow: return "gift.fill"
        case .partyHat: return "party.popper.fill"
        case .beret: return "umbrella.fill"
        case .wizardHat: return "wand.and.stars"
        case .halo: return "sun.max.fill"
        case .crown: return "crown.fill"
        }
    }

    var level: Int {
        switch self {
        case .sprout: return 1
        case .daisy: return 2
        case .bow: return 3
        case .partyHat: return 4
        case .beret: return 5
        case .wizardHat: return 6
        case .halo: return 8
        case .crown: return 10
        }
    }

    var price: Int {
        switch self {
        case .sprout: return 35
        case .daisy: return 80
        case .bow: return 150
        case .partyHat: return 230
        case .beret: return 310
        case .wizardHat: return 420
        case .halo: return 560
        case .crown: return 750
        }
    }
}

/// Jelly body patterns rendered in bubble.wgsl (0..4).
enum BodyPattern: Int, Codable, CaseIterable, Identifiable {
    case plain = 0
    case spots = 1
    case stripes = 2
    case clouds = 3
    case hearts = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .plain: return "Smooth"
        case .spots: return "Polka Dots"
        case .stripes: return "Candy Stripes"
        case .clouds: return "Dream Clouds"
        case .hearts: return "Sweet Hearts"
        }
    }

    var symbol: String {
        switch self {
        case .plain: return "circle.fill"
        case .spots: return "circle.grid.3x3.fill"
        case .stripes: return "line.3.horizontal"
        case .clouds: return "cloud.fill"
        case .hearts: return "heart.fill"
        }
    }

    var level: Int {
        switch self {
        case .plain: return 1
        case .spots: return 2
        case .stripes: return 3
        case .clouds: return 4
        case .hearts: return 5
        }
    }

    var price: Int {
        switch self {
        case .plain: return 0
        case .spots: return 60
        case .stripes: return 95
        case .clouds: return 140
        case .hearts: return 200
        }
    }

    var creaturePattern: PatternType {
        switch self {
        case .plain: return .plain
        case .spots: return .spots
        case .stripes: return .stripes
        case .clouds: return .clouds
        case .hearts: return .hearts
        }
    }
}

/// Growth stages that visibly scale Bubble and unlock radiant shimmer.
enum GrowthStage: Int, CaseIterable {
    case baby = 0
    case sprout = 1
    case buddy = 2
    case radiant = 3

    static func forLevel(_ level: Int) -> GrowthStage {
        switch level {
        case ..<3: return .baby
        case 3..<6: return .sprout
        case 6..<10: return .buddy
        default: return .radiant
        }
    }

    var title: String {
        switch self {
        case .baby: return "Baby Jelly"
        case .sprout: return "Meadow Sprout"
        case .buddy: return "Island Buddy"
        case .radiant: return "Radiant Legend"
        }
    }

    var perk: String {
        switch self {
        case .baby: return "Tiny & extra squishy"
        case .sprout: return "Growing fuller & unlocks body patterns"
        case .buddy: return "Plump, fast & attracts rarer finds"
        case .radiant: return "Shimmers with golden island starlight"
        }
    }
}

/// Interactive tricks Bubble can perform on command.
enum Trick: Int, CaseIterable, Identifiable {
    case spin = 11
    case sing = 12
    case sniff = 13
    case boing = 14
    case zoom = 15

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
        case .spin: return "arrow.trianglehead.2.clockwise.rotate.90"
        case .sing: return "music.note"
        case .sniff: return "magnifyingglass"
        case .boing: return "arrow.up.circle.fill"
        case .zoom: return "wind"
        }
    }

    var unlockLevel: Int {
        switch self {
        case .spin, .sing, .sniff: return 1
        case .boing: return 2
        case .zoom: return 3
        }
    }
}

/// Buildable 3D cozy landmarks placed permanently on Bubble's island.
enum IslandLandmark: UInt32, CaseIterable, Identifiable {
    case campfire = 1
    case lanterns = 2
    case dock = 4
    case flowerArch = 8
    case nestCanopy = 16
    case windChimes = 32

    var id: UInt32 { rawValue }

    var title: String {
        switch self {
        case .campfire: return "Cozy Campfire"
        case .lanterns: return "Pathway Lanterns"
        case .dock: return "Pond Wooden Dock"
        case .flowerArch: return "Blossom Archway"
        case .nestCanopy: return "Starry Nest Canopy"
        case .windChimes: return "Meadow Wind Chimes"
        }
    }

    var blurb: String {
        switch self {
        case .campfire: return "Crackling stone campfire with rising warm embers. Bubble loves visiting it!"
        case .lanterns: return "Four glowing amber lamp posts lining the path from nest to pond."
        case .dock: return "Weathered wooden fishing pier jutting over the pond. Adds bonus stars in Pond Fishing!"
        case .flowerArch: return "Pastel blossom archway that drifts pink petals across the meadow."
        case .nestCanopy: return "Leafy fairy-lit roof over Bubble's nest. Restores sleep energy 2x faster!"
        case .windChimes: return "Golden chimes that play soft meadow melodies and slow Joy decay."
        }
    }

    var symbol: String {
        switch self {
        case .campfire: return "flame.fill"
        case .lanterns: return "lamp.desk.fill"
        case .dock: return "water.waves"
        case .flowerArch: return "camera.macro"
        case .nestCanopy: return "moon.stars.fill"
        case .windChimes: return "music.quarternote.3"
        }
    }

    var level: Int {
        switch self {
        case .campfire: return 1
        case .lanterns: return 2
        case .dock: return 2
        case .flowerArch: return 3
        case .nestCanopy: return 4
        case .windChimes: return 5
        }
    }

    var price: Int {
        switch self {
        case .campfire: return 75
        case .lanterns: return 120
        case .dock: return 165
        case .flowerArch: return 225
        case .nestCanopy: return 310
        case .windChimes: return 420
        }
    }
}

/// Categories in the Island Field Guide.
enum DiscoveryCategory: String, CaseIterable, Identifiable {
    case forage = "Foraged Finds"
    case treasure = "Buried Treasures"
    case critter = "Island Critters"
    case pond = "Pond Catches"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .forage: return "leaf.fill"
        case .treasure: return "sparkles"
        case .critter: return "ladybug.fill"
        case .pond: return "drop.fill"
        }
    }
}

/// All 21 collectible island discoveries (ids 0..20 match engine `last_item`).
struct DiscoveryItem: Identifiable, Equatable {
    let id: Int
    let name: String
    let category: DiscoveryCategory
    let symbol: String
    let rare: Bool
    let stars: Int
    let note: String

    static let all: [DiscoveryItem] = [
        // 0..4 Foraged Finds
        DiscoveryItem(id: 0, name: "Pearly Conch", category: .forage, symbol: "fossil.shell.fill", rare: false, stars: 15, note: "Washed gently onto the sunny beach."),
        DiscoveryItem(id: 1, name: "Glowcap Toadstool", category: .forage, symbol: "umbrella.fill", rare: false, stars: 15, note: "A tiny turquoise mushroom that shimmers in forest shade."),
        DiscoveryItem(id: 2, name: "Four-Leaf Clover", category: .forage, symbol: "leaf.fill", rare: false, stars: 15, note: "Extra lucky! Bubble keeps sniffing it."),
        DiscoveryItem(id: 3, name: "Golden Acorn", category: .forage, symbol: "aqi.medium", rare: false, stars: 18, note: "Polished smooth under the big oak trees."),
        DiscoveryItem(id: 4, name: "Moonpetal Blossom", category: .forage, symbol: "sparkles", rare: true, stars: 40, note: "A rare starlit meadow bloom that smells like honey."),
        // 5..9 Buried Treasures
        DiscoveryItem(id: 5, name: "Sea Glass", category: .treasure, symbol: "drop.halffull", rare: false, stars: 22, note: "Frosted pastel glass tumbled smooth by the tide."),
        DiscoveryItem(id: 6, name: "Honey Amber", category: .treasure, symbol: "hexagon.fill", rare: false, stars: 25, note: "Warm golden resin glowing like captured sunlight."),
        DiscoveryItem(id: 7, name: "Tiny Brass Bell", category: .treasure, symbol: "bell.fill", rare: false, stars: 25, note: "Rings with the sweetest little tinkle when shaken."),
        DiscoveryItem(id: 8, name: "Ancient Marble", category: .treasure, symbol: "circle.inset.filled", rare: false, stars: 28, note: "Swirled glass orb buried long ago."),
        DiscoveryItem(id: 9, name: "Starlight Shard", category: .treasure, symbol: "star.fill", rare: true, stars: 55, note: "A legendary fallen star crystal humming softly."),
        // 10..15 Island Critters
        DiscoveryItem(id: 10, name: "Sunbeam Monarch", category: .critter, symbol: "sun.max.fill", rare: false, stars: 12, note: "Warm amber wings fluttering over wildflowers."),
        DiscoveryItem(id: 11, name: "Sky Morpho", category: .critter, symbol: "wind", rare: false, stars: 14, note: "Dazzling sky-blue butterfly that loves racing Bubble."),
        DiscoveryItem(id: 12, name: "Cloud Moth", category: .critter, symbol: "cloud.fill", rare: false, stars: 12, note: "Soft fluffy cream wings as gentle as marshmallow."),
        DiscoveryItem(id: 13, name: "Peach Fritillary", category: .critter, symbol: "heart.fill", rare: false, stars: 14, note: "Playful coral butterfly that boops Bubble's nose."),
        DiscoveryItem(id: 14, name: "Meadow Firefly", category: .critter, symbol: "sparkle", rare: false, stars: 18, note: "Twinkles over the pond after sunset."),
        DiscoveryItem(id: 15, name: "Rainbow Swallowtail", category: .critter, symbol: "crown.fill", rare: true, stars: 45, note: "A dazzling golden-winged meadow monarch!"),
        // 16..20 Pond Catches
        DiscoveryItem(id: 16, name: "Pebble Minnow", category: .pond, symbol: "fish.fill", rare: false, stars: 15, note: "A tiny friendly fish that tickles the bobber."),
        DiscoveryItem(id: 17, name: "Bubble Koi", category: .pond, symbol: "fish.circle.fill", rare: false, stars: 20, note: "Round and speckled — looks a bit like Bubble!"),
        DiscoveryItem(id: 18, name: "Lotus Frog", category: .pond, symbol: "leaf.circle.fill", rare: false, stars: 24, note: "Rests on lily pads and sings tiny ribbits."),
        DiscoveryItem(id: 19, name: "Sunken Pearl", category: .pond, symbol: "circle.fill", rare: true, stars: 45, note: "An iridescent pond pearl gleaming in the reeds."),
        DiscoveryItem(id: 20, name: "Golden Carp", category: .pond, symbol: "star.circle.fill", rare: true, stars: 60, note: "The sparkling guardian fish of the meadow pond!"),
    ]

    static func byID(_ id: Int) -> DiscoveryItem? {
        all.first { $0.id == id }
    }
}

/// A goal for today.
enum GoalKind: String, Codable, CaseIterable {
    case feed, pet, ball, rushPlay, rushScore, gold, combo, seekFind, seekFast
    case forage, flutterCatch, fishCatch, trick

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
        case .forage: return 3
        case .flutterCatch: return 6
        case .fishCatch: return 3
        case .trick: return 3
        }
    }

    func title(_ target: Int) -> String {
        switch self {
        case .feed: return "Feed Bubble \(target) times"
        case .pet: return "Pet Bubble \(target) times"
        case .ball: return "Play fetch \(target) times"
        case .rushPlay: return "Play Berry Rush \(target) times"
        case .rushScore: return "Score \(target) in one Berry Rush"
        case .gold: return "Catch \(target) golden/rare finds"
        case .combo: return "Get a streak of \(target)"
        case .seekFind: return "Find Bubble \(target) times"
        case .seekFast: return "Find Bubble in under 10 seconds"
        case .forage: return "Forage or dig \(target) island finds"
        case .flutterCatch: return "Catch \(target) butterflies"
        case .fishCatch: return "Reel in \(target) pond catches"
        case .trick: return "Do \(target) cute tricks"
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
        case .forage: return "magnifyingglass"
        case .flutterCatch: return "sparkles"
        case .fishCatch: return "drop.fill"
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
    var stars: Int { 35 }
    var xp: Int { 45 }
}

/// Everything game-like about one creature: level, streak, best scores, hats, patterns, built island landmarks,
/// field guide discoveries, and today's goals. Kept in UserDefaults by creature id so SwiftData stays compatible.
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
    var ownedPatterns: [Int] = [0]
    var wornPattern: Int = 0
    var builtDecor: UInt32 = 0
    var discoveries: [Int: Int] = [:]
    var totalForaged: Int = 0
    var tricksDone: Int = 0
    var goalsDay: String = ""
    var goals: [DailyGoal] = []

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
        ownedPatterns = try c.decodeIfPresent([Int].self, forKey: .ownedPatterns) ?? [0]
        wornPattern = try c.decodeIfPresent(Int.self, forKey: .wornPattern) ?? 0
        builtDecor = try c.decodeIfPresent(UInt32.self, forKey: .builtDecor) ?? 0
        discoveries = try c.decodeIfPresent([Int: Int].self, forKey: .discoveries) ?? [:]
        totalForaged = try c.decodeIfPresent(Int.self, forKey: .totalForaged) ?? 0
        tricksDone = try c.decodeIfPresent(Int.self, forKey: .tricksDone) ?? 0
        goalsDay = try c.decodeIfPresent(String.self, forKey: .goalsDay) ?? ""
        goals = try c.decodeIfPresent([DailyGoal].self, forKey: .goals) ?? []
    }

    // MARK: Levels & Stage

    /// XP needed to go from `level` to the next one.
    static func xpToNext(_ level: Int) -> Int { 70 + 35 * (level - 1) }

    var level: Int {
        var level = 1
        var left = xp
        while left >= PlayerProgress.xpToNext(level) {
            left -= PlayerProgress.xpToNext(level)
            level += 1
        }
        return level
    }

    var stage: GrowthStage { GrowthStage.forLevel(level) }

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

    func bestScore(for game: MiniGame) -> Int {
        switch game {
        case .rush: return bestRush
        case .seek: return bestSeek
        case .flutter: return bestFlutter
        case .fish: return bestFish
        }
    }

    func has(_ landmark: IslandLandmark) -> Bool {
        (builtDecor & landmark.rawValue) != 0
    }

    var uniqueDiscoveries: Int { discoveries.count }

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
        return min(8 * streak, 60)
    }

    /// Four cozy goals for a day, deterministic for the date.
    static func goals(for day: String) -> [DailyGoal] {
        var seed: UInt64 = 1469598103934665603
        for byte in day.utf8 {
            seed ^= UInt64(byte)
            seed = seed &* 1099511628211
        }
        let care: [GoalKind] = [.feed, .pet, .ball, .trick]
        let island: [GoalKind] = [.forage, .fishCatch, .flutterCatch]
        let arcade: [GoalKind] = [.rushPlay, .rushScore, .gold, .combo]
        let seek: [GoalKind] = [.seekFind, .seekFast]
        let picks = [
            care[Int(seed % UInt64(care.count))],
            island[Int((seed / 5) % UInt64(island.count))],
            arcade[Int((seed / 19) % UInt64(arcade.count))],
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
