import Foundation
import QuartzCore

/// Bubble's passing thoughts: what he needs, his own musings, and now and then a headline from today's news.
extension GameModel {
    /// How long a thought stays up, and how long until the next one.
    static let thoughtShown: CFTimeInterval = 9
    static let thoughtEvery: CFTimeInterval = 22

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
        // news gets a fair share when there is some
        if NewsService.enabled, let headline = headlines.randomElement(), Bool.random() {
            thought = "I heard: \(headline)"
        } else {
            thought = pool.randomElement()
        }
        creature.currentThought = thought
    }

    /// Fetch headlines at most every 30 minutes, in the background.
    func refreshNewsIfDue() {
        guard NewsService.enabled, !fetchingNews, Date.now.timeIntervalSince(lastNewsFetch) > 30 * 60 else { return }
        fetchingNews = true
        lastNewsFetch = .now
        Task { @MainActor in
            let fresh = await NewsService.shared.fetchLatestNews()
            if !fresh.isEmpty { self.headlines = fresh }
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

    /// Settings changed: drop what we have so the next thought uses the new choice.
    func newsSettingsChanged() {
        headlines = []
        lastNewsFetch = .distantPast
        if thought?.hasPrefix("I heard:") == true { thought = nil }
    }
}
