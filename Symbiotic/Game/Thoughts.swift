import Foundation
import QuartzCore

/// Bubble's passing thoughts: what he needs, his own musings, and once in a while a brand-new headline. News only
/// comes up when a story has just broken (published within the last 45 minutes and not seen before), at random,
/// and never more than 3 times in any hour.
extension GameModel {
    /// How long a thought stays up, and how long until the next one.
    static let thoughtShown: CFTimeInterval = 9
    static let thoughtEvery: CFTimeInterval = 22
    /// News: how new a story must be to count as breaking, how often to check, and the hourly cap.
    static let breakingWindow: TimeInterval = 45 * 60
    static let newsCheckEvery: TimeInterval = 10 * 60
    static let newsPerHour = 3
    private static let seenKey = "newsSeen"
    private static let toldKey = "newsTold"
    private static let nextNewsKey = "newsNextAllowed"

    func tickThoughts(_ creature: Creature, now: CFTimeInterval) {
        refreshNewsIfDue()
        if thought != nil, now - lastThought > GameModel.thoughtShown {
            thought = nil
        }
        guard now - lastThought >= GameModel.thoughtEvery, activeGame == nil, results == nil else { return }
        lastThought = now
        if isSleeping {
            thought = ["Zzz...", "Dreaming of berries...", "Mmm... soft clouds..."].randomElement()
            creature.currentThought = thought
            return
        }
        var pool: [String] = []
        if creature.hunger < 0.4 { pool += ["Something yummy would be nice.", "My tummy is rumbling..."] }
        if creature.energy < 0.4 { pool += ["Dreaming of a soft cloud to sleep on.", "So... sleepy..."] }
        if creature.happiness < 0.4 { pool += ["Will you play with me?", "I miss you."] }
        let musings: [String]
        switch creature.personality ?? .curious {
        case .philosophical: musings = ["Why do I wobble? Why don't I spill?", "Are clouds just giant blobs of water?", "What's past the edge of the sea?"]
        case .cynical: musings = ["The grass is always greener over that hill.", "Another day, another waddle.", "That rock has been staring at me."]
        case .joyous: musings = ["I love the way the wind tickles my edges!", "Today is the best day ever!", "Flowers! So many flowers!"]
        case .sleepy: musings = ["I could go for a hundred year nap.", "Everything is so... soft.", "Is it nap time yet?"]
        case .curious: musings = ["I wonder what's over that hill...", "The sky is so big.", "What does that flower smell like?", "Something rustled over there!"]
        }
        pool += musings
        if let headline = nextBreakingNews() {
            thought = "I heard: \(headline)"
        } else {
            thought = pool.randomElement()
        }
        creature.currentThought = thought
    }

    /// A breaking story to mention now, or nil. He mentions one only when a story is waiting, the hour's cap
    /// isn't reached, a random gap (12 to 30 minutes) since the last one has passed, and a coin flip says so.
    private func nextBreakingNews() -> String? {
        guard NewsService.enabled else { return nil }
        let now = Date.now
        freshNews.removeAll { ($0.published.map { now.timeIntervalSince($0) } ?? .infinity) > 2 * 60 * 60 }
        guard !freshNews.isEmpty else { return nil }
        let d = UserDefaults.standard
        let told = (d.array(forKey: GameModel.toldKey) as? [Double] ?? []).filter { now.timeIntervalSince1970 - $0 < 3600 }
        guard told.count < GameModel.newsPerHour else { return nil }
        guard now.timeIntervalSince1970 >= d.double(forKey: GameModel.nextNewsKey), Bool.random() else { return nil }
        let item = freshNews.removeFirst()
        d.set(told + [now.timeIntervalSince1970], forKey: GameModel.toldKey)
        d.set(now.timeIntervalSince1970 + Double.random(in: 12 * 60...30 * 60), forKey: GameModel.nextNewsKey)
        return item.title
    }

    /// Check the feed every 10 minutes, in the background. Stories he hasn't seen before that were published
    /// within the breaking window go on his list; everything else is just marked seen, so old news never comes up.
    func refreshNewsIfDue() {
        guard NewsService.enabled, !fetchingNews, Date.now.timeIntervalSince(lastNewsFetch) > GameModel.newsCheckEvery else { return }
        fetchingNews = true
        lastNewsFetch = .now
        Task { @MainActor in
            let items = await NewsService.shared.fetchLatestNews()
            let d = UserDefaults.standard
            var seen = d.stringArray(forKey: GameModel.seenKey) ?? []
            let known = Set(seen)
            let now = Date.now
            for item in items where !known.contains(item.title) {
                seen.append(item.title)
                if let p = item.published, now.timeIntervalSince(p) < GameModel.breakingWindow, now.timeIntervalSince(p) > -300 {
                    self.freshNews.append(item)
                }
            }
            self.freshNews.sort { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            if !items.isEmpty { d.set(Array(seen.suffix(400)), forKey: GameModel.seenKey) }
            self.fetchingNews = false
        }
    }

    static let clearViewKey = "clearView"

    /// Clear view: trees, bushes and rocks between the camera and Bubble aren't drawn while zoomed in (on unless turned off).
    static var clearViewOn: Bool {
        UserDefaults.standard.object(forKey: clearViewKey) == nil ? true : UserDefaults.standard.bool(forKey: clearViewKey)
    }

    func pushClearView(_ engine: OpaquePointer) {
        sym_engine_set_clear_view(engine, GameModel.clearViewOn ? 1 : 0)
    }

    static let caveHomeKey = "caveHome"

    /// Home: a little cave instead of the nest (off unless turned on).
    func pushHome(_ engine: OpaquePointer) {
        sym_engine_set_cave(engine, UserDefaults.standard.bool(forKey: GameModel.caveHomeKey) ? 1 : 0)
    }

    /// Settings changed: drop what we have so the next thought uses the new choice.
    func newsSettingsChanged() {
        freshNews = []
        lastNewsFetch = .distantPast
        if thought?.hasPrefix("I heard:") == true { thought = nil }
    }
}
