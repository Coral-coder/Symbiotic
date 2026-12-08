import Foundation
import SwiftData
import SwiftUI
import UserNotifications

// The stored properties, enums and enum cases below are exactly those of the previous
// TestFlight build, so a save from that build still opens. Do not rename or remove any of them.

enum PatternType: String, Codable, CaseIterable {
    case plain, spots, stripes, clouds, hearts
}

enum ShapeType: String, Codable, CaseIterable {
    case blob, round, star, spiky, ethereal, cuboid // cuboid kept for legacy data compatibility
}

enum PersonalityType: String, Codable, CaseIterable {
    case curious, philosophical, cynical, joyous, sleepy
}

@Model
final class Creature {
    var id: UUID = UUID()
    var name: String = "My Friend"
    var birthday: Date = Date()

    // Genetics
    var hue: Double = 0.0 // 0-360
    var hue2: Double?
    var hue3: Double?
    var pattern: PatternType = PatternType.plain
    var shape: ShapeType = ShapeType.blob
    var interests: [String] = []

    // Stats (0.0 to 1.0)
    var hunger: Double = 1.0
    var energy: Double = 1.0
    var happiness: Double = 1.0

    // Game State
    var points: Int = 0
    var lastUpdated: Date = Date()
    var worldSeed: Int = 0
    // Sentience
    var personality: PersonalityType? = PersonalityType.curious
    var currentThought: String? = "Thinking about the sky..."

    // Constants for Decay (Full depletion time)
    static let hungerLifespan: TimeInterval = 15 * 3600 // 15 hours
    static let energyLifespan: TimeInterval = 20 * 3600 // 20 hours
    static let happinessLifespan: TimeInterval = 24 * 3600 // 24 hours

    // Base Attributes (Inherited)
    var strength: Int = 10
    var speed: Int = 10
    var vitality: Int = 10

    init(name: String, hue: Double, hue2: Double? = nil, hue3: Double? = nil, pattern: PatternType, shape: ShapeType, interests: [String] = []) {
        self.name = name
        self.hue = hue
        self.hue2 = hue2
        self.hue3 = hue3
        self.pattern = pattern
        self.shape = shape
        self.interests = interests
        self.personality = PersonalityType.allCases.randomElement()!
        self.worldSeed = Int.random(in: 1...99999999)
    }

    var timeAlive: TimeInterval {
        Date.now.timeIntervalSince(birthday)
    }

    // Background Simulation: needs drop while the app is away.
    func applyBackgroundDecay() {
        let now = Date.now
        let elapsed = now.timeIntervalSince(lastUpdated)

        guard elapsed > 0 else { return }

        // Linear decay
        let hungerDrop = elapsed / Creature.hungerLifespan
        let happinessDrop = elapsed / Creature.happinessLifespan

        // Energy only decays in background at a base rate (0.2x speed)
        // as if he is dreaming but not moving.
        let energyDrop = (elapsed / Creature.energyLifespan) * 0.2

        hunger = max(0.0, hunger - hungerDrop)
        energy = max(0.0, energy - energyDrop)
        happiness = max(0.0, happiness - happinessDrop)

        // Earn passive points for staying alive and healthy (1 point per hour of high happiness)
        if happiness > 0.8 {
            let passivePoints = Int(elapsed / 3600)
            points += passivePoints
        }

        lastUpdated = now
    }

    var color: Color {
        Color(hue: hue / 360.0, saturation: 0.4, brightness: 0.9)
    }
}

// MARK: - Notification Service

@MainActor
final class NotificationService {
    static let shared = NotificationService()

    private init() {}

    func requestPermissions() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            if let error = error {
                print("Notification permissions error: \(error.localizedDescription)")
            } else if !granted {
                print("Notification permissions not granted")
            }
        }
    }

    func scheduleNeedsAlert(for creatureName: String, reason: String, after timeInterval: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = "\(creatureName) needs you!"
        content.body = reason
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeInterval, repeats: false)
        let request = UNNotificationRequest(identifier: "needs_alert_\(UUID().uuidString)", content: content, trigger: trigger)

        UNUserNotificationCenter.current().add(request)
    }

    func scheduleReminders(for creature: Creature) {
        // Clear old ones
        cancelAllNotifications()

        // Calculate when hunger hits 20%
        let hungerDepletionRate: Double = 1.0 / Creature.hungerLifespan
        let timeToHungerAlert = (creature.hunger - 0.2) / hungerDepletionRate

        if timeToHungerAlert > 60 {
            scheduleNeedsAlert(
                for: creature.name,
                reason: "\(creature.name) is getting really hungry!",
                after: timeToHungerAlert
            )
        }

        // Energy alert (10%). Away from the app energy drops at 0.2x, as in applyBackgroundDecay.
        let energyDepletionRate: Double = 0.2 / Creature.energyLifespan
        let timeToEnergyAlert = (creature.energy - 0.1) / energyDepletionRate

        if timeToEnergyAlert > 60 {
            scheduleNeedsAlert(
                for: creature.name,
                reason: "\(creature.name) is exhausted and needs rest!",
                after: timeToEnergyAlert
            )
        }
    }

    func cancelAllNotifications() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
