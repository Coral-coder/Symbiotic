import Foundation

/// The two mini-games.
enum MiniGame: Int, Codable, CaseIterable, Identifiable {
    case rush = 1
    case seek = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .rush: return "Berry Rush"
        case .seek: return "Hide and Seek"
        }
    }

    var blurb: String {
        switch self {
        case .rush: return "Berries rain down for 45 seconds. Tap the ground to send Bubble after them. Gold ones are worth 5, sour purple ones cost 3."
        case .seek: return "Bubble hides behind a bush or rock while you count. Look around the island and tap him. Faster finds score more."
        }
    }

    var symbol: String {
        switch self {
        case .rush: return "cloud.rain.fill"
        case .seek: return "eye.fill"
        }
    }

    var hue: Double {
        switch self {
        case .rush: return 0.96
        case .seek: return 0.42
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

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .sprout: return "Sprout"
        case .daisy: return "Daisy"
        case .bow: return "Bow"
        case .partyHat: return "Party Hat"
        case .crown: return "Crown"
        }
    }

    var symbol: String {
        switch self {
        case .sprout: return "leaf.fill"
        case .daisy: return "camera.macro"
        case .bow: return "gift.fill"
        case .partyHat: return "party.popper.fill"
        case .crown: return "crown.fill"
        }
    }

    var level: Int {
        switch self {
        case .sprout: return 2
        case .daisy: return 3
        case .bow: return 5
        case .partyHat: return 7
        case .crown: return 10
        }
    }

    var price: Int {
        switch self {
        case .sprout: return 40
        case .daisy: return 100
        case .bow: return 200
        case .partyHat: return 350
        case .crown: return 700
        }
    }
}

/// A goal for today.
enum GoalKind: String, Codable, CaseIterable {
    case feed, pet, ball, rushPlay, rushScore, gold, combo, seekFind, seekFast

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
        }
    }

    func title(_ target: Int) -> String {
        switch self {
        case .feed: return "Feed Bubble \(target) times"
        case .pet: return "Pet Bubble \(target) times"
        case .ball: return "Bump the ball \(target) times"
        case .rushPlay: return "Play Berry Rush \(target) times"
        case .rushScore: return "Score \(target) in one Berry Rush"
        case .gold: return "Catch \(target) golden berries"
        case .combo: return "Get a streak of \(target) berries"
        case .seekFind: return "Find Bubble \(target) times"
        case .seekFast: return "Find Bubble in under 10 seconds"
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

/// Everything game-like about one creature: level, streak, best scores, hats, today's goals.
/// Kept in UserDefaults by creature id, so the SwiftData store from earlier builds is untouched.
struct PlayerProgress: Codable, Equatable {
    var xp: Int = 0
    var streak: Int = 0
    var lastPlayDay: String = ""
    var bestRush: Int = 0
    var bestSeek: Int = 0
    var gamesPlayed: Int = 0
    var ownedHats: [Int] = []
    var wornHat: Int = 0
    var goalsDay: String = ""
    var goals: [DailyGoal] = []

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

    /// Three goals for a day, the same all day.
    static func goals(for day: String) -> [DailyGoal] {
        var seed: UInt64 = 1469598103934665603
        for byte in day.utf8 {
            seed ^= UInt64(byte)
            seed = seed &* 1099511628211
        }
        // one care goal, one Berry Rush goal, one Hide and Seek goal
        let care: [GoalKind] = [.feed, .pet, .ball]
        let rush: [GoalKind] = [.rushPlay, .rushScore, .gold, .combo]
        let seek: [GoalKind] = [.seekFind, .seekFast]
        let picks = [
            care[Int(seed % UInt64(care.count))],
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
