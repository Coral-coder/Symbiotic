import Foundation
import SwiftData
import SwiftUI

enum PatternType: String, Codable, CaseIterable {
    case plain, spots, stripes, clouds, hearts
}

enum ShapeType: String, Codable, CaseIterable {
    case blob, round, star, spiky, ethereal
}

@Model
final class Creature {
    var id: UUID = UUID()
    var name: String = "Unnamed"
    var birthday: Date = Date()
    
    // Genetics
    var hue: Double = 0.0 // 0-360
    var pattern: PatternType = PatternType.plain
    var shape: ShapeType = ShapeType.blob
    
    // Stats (0.0 to 1.0)
    var hunger: Double = 1.0
    var energy: Double = 1.0
    var happiness: Double = 1.0
    
    // Base Attributes (Inherited)
    var strength: Int = 10
    var speed: Int = 10
    var vitality: Int = 10
    
    init(name: String, hue: Double, pattern: PatternType, shape: ShapeType) {
        self.name = name
        self.hue = hue
        self.pattern = pattern
        self.shape = shape
    }
    
    static func random(name: String = "New Friend") -> Creature {
        return Creature(
            name: name,
            hue: Double.random(in: 0...360),
            pattern: PatternType.allCases.randomElement()!,
            shape: ShapeType.allCases.randomElement()!
        )
    }
    
    // Care actions
    func feed() {
        hunger = min(1.0, hunger + 0.2)
        happiness = min(1.0, happiness + 0.05)
    }
    
    func play() {
        if energy > 0.1 {
            energy -= 0.15
            happiness = min(1.0, happiness + 0.2)
        }
    }
    
    func rest() {
        energy = min(1.0, energy + 0.3)
        hunger -= 0.05
    }
    
    func pet() {
        happiness = min(1.0, happiness + 0.02)
    }
    
    static func breed(p1: Creature, p2: Creature, name: String = "Baby") -> Creature {
        // Average hue with mutation
        var mixedHue = (p1.hue + p2.hue) / 2.0
        if Double.random(in: 0...1) < 0.1 {
            mixedHue = (mixedHue + Double.random(in: -30...30)).truncatingRemainder(dividingBy: 360)
        }
        
        // Randomly pick shape/pattern from parents or mutate
        let mixedPattern = Double.random(in: 0...1) < 0.05 ? PatternType.allCases.randomElement()! : (Bool.random() ? p1.pattern : p2.pattern)
        let mixedShape = Double.random(in: 0...1) < 0.05 ? ShapeType.allCases.randomElement()! : (Bool.random() ? p1.shape : p2.shape)
        
        let offspring = Creature(name: name, hue: mixedHue, pattern: mixedPattern, shape: mixedShape)
        
        // Inherit stats
        offspring.strength = (p1.strength + p2.strength) / 2 + Int.random(in: -1...1)
        offspring.speed = (p1.speed + p2.speed) / 2 + Int.random(in: -1...1)
        offspring.vitality = (p1.vitality + p2.vitality) / 2 + Int.random(in: -1...1)
        
        return offspring
    }
    
    var color: Color {
        Color(hue: hue / 360.0, saturation: 0.4, brightness: 0.9)
    }
}
