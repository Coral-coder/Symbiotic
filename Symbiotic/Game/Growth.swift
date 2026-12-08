import Foundation
import SwiftUI

/// How a creature grows up. Every kind of care is counted, and the counts decide both how big he gets
/// (his stage) and how he looks: berries make him round, ball play gives him bouncy ears, petting grows a
/// soft tuft, sleep grows a glowing antenna, and games give him a little tail. His pattern comes from his genes
/// and fills in as he grows.
/// Kept in UserDefaults by creature id, beside PlayerProgress, so the SwiftData store from earlier builds is untouched.
struct Growth: Codable, Equatable {
    var fed: Int = 0
    var petted: Int = 0
    var played: Int = 0
    var slept: Int = 0
    var games: Int = 0
    var berries: Int = 0
    var found: Int = 0
    /// Growth he already had when this build first saw him (from his age and level), so nobody starts over.
    var head: Int = 0
    /// True once a plain blob has grown his own pattern (it happens once, as he becomes a teen).
    var patternGrown: Bool = false

    enum Stage: Int, CaseIterable {
        case baby, kid, teen, adult

        var title: String {
            switch self {
            case .baby: return "Baby"
            case .kid: return "Kid"
            case .teen: return "Teen"
            case .adult: return "Grown up"
            }
        }

        /// Growth points where this stage starts.
        var start: Int {
            switch self {
            case .baby: return 0
            case .kid: return 60
            case .teen: return 220
            case .adult: return 500
            }
        }

        /// Size at the start of this stage (1 is the size of earlier builds).
        var size: Double {
            switch self {
            case .baby: return 0.72
            case .kid: return 0.83
            case .teen: return 0.93
            case .adult: return 1.0
            }
        }

        var next: Stage? { Stage(rawValue: rawValue + 1) }
    }

    /// One way care shapes him.
    enum Trait: String, CaseIterable, Identifiable {
        case plump, ears, tuft, antenna, tail

        var id: String { rawValue }

        var title: String {
            switch self {
            case .plump: return "Round"
            case .ears: return "Bouncy ears"
            case .tuft: return "Soft tuft"
            case .antenna: return "Dream antenna"
            case .tail: return "Explorer tail"
            }
        }

        var how: String {
            switch self {
            case .plump: return "Grows with berries and meals"
            case .ears: return "Grows with ball play and Berry Rush"
            case .tuft: return "Grows with petting"
            case .antenna: return "Grows with naps in his nest"
            case .tail: return "Grows with Hide and Seek and games"
            }
        }

        var symbol: String {
            switch self {
            case .plump: return "circle.fill"
            case .ears: return "hare.fill"
            case .tuft: return "hand.raised.fill"
            case .antenna: return "moon.stars.fill"
            case .tail: return "map.fill"
            }
        }

        var tint: Color {
            switch self {
            case .plump: return Color(hue: 0.96, saturation: 0.5, brightness: 0.98)
            case .ears: return Color(hue: 0.55, saturation: 0.55, brightness: 0.95)
            case .tuft: return Color(hue: 0.85, saturation: 0.4, brightness: 0.95)
            case .antenna: return Color(hue: 0.68, saturation: 0.45, brightness: 0.98)
            case .tail: return Color(hue: 0.33, saturation: 0.5, brightness: 0.85)
            }
        }
    }

    /// Growth points from care.
    var points: Int { head + fed * 3 + petted + played * 2 + slept * 6 + games * 5 + berries / 4 + found * 2 }

    var stage: Stage {
        Stage.allCases.last(where: { points >= $0.start }) ?? .baby
    }

    /// (points into this stage, points this stage needs), nil when grown up.
    var stageProgress: (Int, Int)? {
        guard let next = stage.next else { return nil }
        return (points - stage.start, next.start - stage.start)
    }

    /// Size, easing smoothly from one stage to the next; grown ups keep filling out a little.
    var size: Double {
        let s = stage
        guard let next = s.next else {
            let extra = Double(points - s.start) / 900
            return s.size + 0.07 * (1 - exp(-extra))
        }
        let k = Double(points - s.start) / Double(next.start - s.start)
        return s.size + (next.size - s.size) * min(max(k, 0), 1)
    }

    /// How much of the grown features show at his size: none on a baby, all of them grown up.
    var maturity: Double { min(max((size - 0.72) / 0.28, 0), 1) }

    /// How strong a trait is (0..1), before maturity.
    func raw(_ trait: Trait) -> Double {
        let x: Double
        switch trait {
        case .plump: x = (Double(fed) + Double(berries) / 6) / 45
        case .ears: x = (Double(played) + Double(games) * 1.5) / 35
        case .tuft: x = Double(petted) / 160
        case .antenna: x = Double(slept) / 10
        case .tail: x = (Double(found) + Double(games)) / 22
        }
        return 1 - exp(-x)
    }

    /// How strong a trait shows now (0..1).
    func shown(_ trait: Trait) -> Double { raw(trait) * maturity }

    /// The pattern a plain blob grows into, from the care he got most.
    var earnedPattern: PatternType {
        switch strongest {
        case .plump, .none: return .spots
        case .ears: return .stripes
        case .tuft: return .hearts
        case .antenna: return .clouds
        case .tail: return .stripes
        }
    }

    /// The trait care has grown most, if any has started to show.
    var strongest: Trait? {
        let best = Trait.allCases.max(by: { raw($0) < raw($1) })
        guard let best, raw(best) > 0.15 else { return nil }
        return best
    }

    // MARK: Storage

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fed = try c.decodeIfPresent(Int.self, forKey: .fed) ?? 0
        petted = try c.decodeIfPresent(Int.self, forKey: .petted) ?? 0
        played = try c.decodeIfPresent(Int.self, forKey: .played) ?? 0
        slept = try c.decodeIfPresent(Int.self, forKey: .slept) ?? 0
        games = try c.decodeIfPresent(Int.self, forKey: .games) ?? 0
        berries = try c.decodeIfPresent(Int.self, forKey: .berries) ?? 0
        found = try c.decodeIfPresent(Int.self, forKey: .found) ?? 0
        head = try c.decodeIfPresent(Int.self, forKey: .head) ?? 0
        patternGrown = try c.decodeIfPresent(Bool.self, forKey: .patternGrown) ?? false
    }

    static func key(for id: UUID) -> String { "growth." + id.uuidString }

    static func load(for creature: Creature, progress: PlayerProgress) -> Growth {
        if let data = UserDefaults.standard.data(forKey: key(for: creature.id)),
           let value = try? JSONDecoder().decode(Growth.self, from: data) {
            return value
        }
        // First time this build sees him: carry over the growing he has already done.
        var growth = Growth()
        let days = max(0, creature.timeAlive / 86_400)
        if days >= 14 {
            growth.head = Stage.adult.start
        } else {
            growth.head = min(Stage.adult.start, Int(days * 40) + progress.xp / 4)
        }
        return growth
    }

    func save(for id: UUID) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Growth.key(for: id))
        }
    }
}

extension PatternType {
    /// The engine's pattern id.
    var engineID: Int32 {
        switch self {
        case .plain: return 0
        case .spots: return 1
        case .stripes: return 2
        case .clouds: return 3
        case .hearts: return 4
        }
    }

    var title: String {
        switch self {
        case .plain: return "Plain"
        case .spots: return "Spots"
        case .stripes: return "Stripes"
        case .clouds: return "Clouds"
        case .hearts: return "Hearts"
        }
    }
}

/// How he's growing up: his stage, how far to the next one, and what each kind of care is growing on him.
struct GrowthSheet: View {
    let model: GameModel
    let creature: Creature

    var body: some View {
        let growth = model.growth
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: growth.stage == .adult ? "sparkles" : "leaf.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color(hue: 0.33, saturation: 0.5, brightness: 0.85))
                        .frame(width: 54, height: 54)
                        .background(Color.primary.opacity(0.07), in: Circle())
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(creature.name) is a \(growth.stage.title.lowercased())")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                        if let part = growth.stageProgress, let next = growth.stage.next {
                            let into = part.0
                            let need = part.1
                            ProgressView(value: Double(into), total: Double(max(need, 1)))
                                .tint(Color(hue: 0.33, saturation: 0.5, brightness: 0.85))
                            Text("\(into) of \(need) growth to \(next.title.lowercased())")
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("All grown up, and still filling out a little with care.")
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 8)

                Text("How care shapes him")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                ForEach(Growth.Trait.allCases) { trait in
                    row(trait, growth: growth)
                }

                HStack(spacing: 10) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(Color.primary.opacity(0.07), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pattern: \(creature.pattern.title)")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        Text(creature.pattern == .plain ? "From his genes. Plain blobs stay smooth." : "From his genes. It fills in as he grows.")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(growth.stage == .baby
                     ? "Babies stay smooth. Features start to show as he grows into a kid."
                     : "Features show more as he grows. Mix your care to grow a mix of features.")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    private func row(_ trait: Growth.Trait, growth: Growth) -> some View {
        HStack(spacing: 12) {
            Image(systemName: trait.symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(trait.tint)
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text(trait.title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                ProgressView(value: growth.raw(trait), total: 1)
                    .tint(trait.tint)
                Text(trait.how)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text("\(Int((growth.raw(trait) * 100).rounded()))%")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
