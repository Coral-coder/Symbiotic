import Foundation
import SwiftUI

/// What a creature passes on to a baby.
struct Genes: Codable, Equatable {
    var hue: Double
    var hue2: Double
    var hue3: Double
    var pattern: String
    var shape: String
    var strength: Int = 10
    var speed: Int = 10
    var vitality: Int = 10

    init(hue: Double, hue2: Double, hue3: Double, pattern: String, shape: String,
         strength: Int = 10, speed: Int = 10, vitality: Int = 10) {
        self.hue = hue
        self.hue2 = hue2
        self.hue3 = hue3
        self.pattern = pattern
        self.shape = shape
        self.strength = strength
        self.speed = speed
        self.vitality = vitality
    }

    init(_ creature: Creature) {
        self.init(hue: creature.hue,
                  hue2: creature.hue2 ?? creature.hue + 40,
                  hue3: creature.hue3 ?? creature.hue + 300,
                  pattern: creature.pattern.rawValue,
                  shape: creature.shape.rawValue,
                  strength: creature.strength, speed: creature.speed, vitality: creature.vitality)
    }

    var patternType: PatternType { PatternType(rawValue: pattern) ?? .plain }
    var shapeType: ShapeType { ShapeType(rawValue: shape) ?? .blob }

    private static func wrap(_ h: Double) -> Double {
        var v = h.truncatingRemainder(dividingBy: 360)
        if v < 0 { v += 360 }
        return v
    }

    /// A baby's genes: each color from one parent or the other with a small drift (now and then a new color),
    /// the pattern from either parent (now and then a new one), and stats between the two.
    static func mix(_ a: Genes, _ b: Genes) -> Genes {
        func pick(_ x: Double, _ y: Double) -> Double {
            if Double.random(in: 0..<1) < 0.06 { return Double.random(in: 0..<360) }
            return wrap((Bool.random() ? x : y) + Double.random(in: -14...14))
        }
        let fancy: [PatternType] = [.spots, .stripes, .clouds, .hearts]
        var pattern = Bool.random() ? a.patternType : b.patternType
        if pattern == .plain, a.patternType == .plain, b.patternType == .plain, Double.random(in: 0..<1) < 0.2 {
            pattern = fancy.randomElement() ?? .spots
        } else if Double.random(in: 0..<1) < 0.1 {
            pattern = fancy.randomElement() ?? .spots
        }
        func stat(_ x: Int, _ y: Int) -> Int { max(1, min(30, (x + y) / 2 + Int.random(in: -2...2))) }
        return Genes(hue: pick(a.hue, b.hue), hue2: pick(a.hue2, b.hue2), hue3: pick(a.hue3, b.hue3),
                     pattern: pattern.rawValue, shape: (Bool.random() ? a.shapeType : b.shapeType).rawValue,
                     strength: stat(a.strength, b.strength), speed: stat(a.speed, b.speed),
                     vitality: stat(a.vitality, b.vitality))
    }
}

/// An egg waiting to hatch beside the nest.
struct Egg: Codable, Identifiable, Equatable {
    var id = UUID()
    var genes: Genes
    /// Parents' names, for the family list.
    var parents: [String]
    var laid = Date()
    var hatchAfter: TimeInterval = 30 * 60

    var progress: Double { min(max(Date.now.timeIntervalSince(laid) / hatchAfter, 0), 1) }
    var minutesLeft: Int { max(0, Int(ceil((hatchAfter - Date.now.timeIntervalSince(laid)) / 60))) }
}

/// The household: who is partnered with whom, whose babies are whose, eggs, and the Bluetooth setting.
/// Kept in UserDefaults beside Growth and PlayerProgress, so the SwiftData store from earlier builds is untouched.
struct Family: Codable, Equatable {
    /// creature id -> partner id, both ways.
    var partners: [String: String] = [:]
    /// child id -> parents' names.
    var parents: [String: [String]] = [:]
    var eggs: [Egg] = []
    /// creature id -> last time a cuddle made an egg.
    var lastEgg: [String: Date] = [:]
    /// Find nearby friends over Bluetooth. Off until she turns it on.
    var findNearby = false
    /// A random id this phone shows to nearby phones, so they can tell it apart. Not tied to anything else.
    var token = UUID().uuidString

    static let key = "family"
    /// Time between eggs for the same creature.
    static let eggGap: TimeInterval = 20 * 3600

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        partners = try c.decodeIfPresent([String: String].self, forKey: .partners) ?? [:]
        parents = try c.decodeIfPresent([String: [String]].self, forKey: .parents) ?? [:]
        eggs = try c.decodeIfPresent([Egg].self, forKey: .eggs) ?? []
        lastEgg = try c.decodeIfPresent([String: Date].self, forKey: .lastEgg) ?? [:]
        findNearby = try c.decodeIfPresent(Bool.self, forKey: .findNearby) ?? false
        token = try c.decodeIfPresent(String.self, forKey: .token) ?? UUID().uuidString
    }

    static func load() -> Family {
        if let data = UserDefaults.standard.data(forKey: key),
           let value = try? JSONDecoder().decode(Family.self, from: data) {
            return value
        }
        let fresh = Family()
        fresh.save()
        return fresh
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Family.key)
        }
    }

    func partner(of id: UUID) -> UUID? {
        partners[id.uuidString].flatMap(UUID.init(uuidString:))
    }

    mutating func pair(_ a: UUID, _ b: UUID) {
        partners[a.uuidString] = b.uuidString
        partners[b.uuidString] = a.uuidString
    }

    func nextEgg(for id: UUID) -> Date? {
        guard let last = lastEgg[id.uuidString] else { return nil }
        let next = last.addingTimeInterval(Family.eggGap)
        return next > .now ? next : nil
    }

    static let babyNames = ["Pip", "Dew", "Mochi", "Puddle", "Bean", "Fizz", "Sprinkle", "Tofu", "Nib", "Plum",
                            "Pebble", "Bloop", "Wisp", "Tumble", "Jelly", "Nugget", "Button", "Drop", "Squish", "Bun"]

    static func babyName(avoiding used: Set<String>) -> String {
        let free = babyNames.filter { !used.contains($0) }
        if let name = free.randomElement() { return name }
        return "\(babyNames.randomElement() ?? "Pip") \(used.count + 1)"
    }
}

/// A coral partner: warm coral to rose, with spots.
enum PartnerLook {
    static let name = "Coral"
    static let hue: Double = 12
    static let hue2: Double = 345
    static let hue3: Double = 40
    static let pattern = PatternType.spots
}

// MARK: - Family sheet

struct FamilySheet: View {
    let model: GameModel
    let active: Creature
    let careFor: (Creature) -> Void

    @State private var renaming: Creature?
    @State private var newName = ""

    private let rose = Color(hue: 0.96, saturation: 0.55, brightness: 0.98)
    private let sky = Color(hue: 0.55, saturation: 0.45, brightness: 0.95)

    var body: some View {
        let members = model.household()
        let partner = model.partner()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(active.name)'s family")
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .padding(.top, 8)

                if partner == nil {
                    card {
                        Text("Find \(active.name) a partner")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                        Text("A coral blob with spots moves in, follows \(active.name) around and sleeps beside the nest. When both are teens or older, they can cuddle and make an egg.")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.secondary)
                        Button {
                            model.adoptPartner()
                        } label: {
                            pill("Welcome \(PartnerLook.name)", tint: rose)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let partner {
                    card {
                        let reason = model.cuddleBlocker()
                        Text("\(active.name) and \(partner.name)")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                        if let egg = model.family.eggs.first {
                            Text(egg.progress >= 1 ? "The egg is hatching!" :
                                    "An egg is beside the nest. It hatches in about \(egg.minutesLeft) min, while the app is open.")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                        } else if let reason {
                            Text(reason)
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("They're ready. A cuddle makes an egg that mixes their colors and patterns.")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            model.cuddle()
                        } label: {
                            pill("Cuddle", tint: rose)
                        }
                        .buttonStyle(.plain)
                        .disabled(reason != nil)
                        .opacity(reason == nil ? 1 : 0.45)
                    }
                }

                if members.count > 1 {
                    Text("Everyone")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    ForEach(members, id: \.id) { member in
                        row(member)
                    }
                    Text("Only the one you care for gets hungry and tired. The others keep their needs until you switch.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                nearbySection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let renaming { model.rename(renaming, to: newName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func row(_ member: Creature) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(LinearGradient(colors: [swatch(member.hue), swatch(member.hue2 ?? member.hue + 40)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                    .font(.system(.body, design: .rounded, weight: .bold))
                Text(model.describe(member))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if member.id == active.id {
                Text("Caring")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    careFor(member)
                } label: {
                    Text("Care for")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Rename") {
                newName = member.name
                renaming = member
            }
        }
    }

    @ViewBuilder
    private var nearbySection: some View {
        let nearby = model.nearby
        Text("Nearby friends")
            .font(.system(.headline, design: .rounded, weight: .bold))
        card {
            Toggle(isOn: Binding(get: { model.family.findNearby }, set: { model.setFindNearby($0) })) {
                Text("Find nearby friends")
                    .font(.system(.body, design: .rounded, weight: .semibold))
            }
            .tint(sky)
            Text("Uses Bluetooth to find other phones running Symbiotic close by, with no internet and no server. Only \(active.name)'s name and looks are shared, and only while this is on and the app is open.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
            if model.family.findNearby {
                Text(nearby.status)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        if let ask = nearby.eggAsk {
            card {
                Text("\(ask.name) would like to make an egg with \(active.name)")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Text("Both phones get an egg that mixes the two of them.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack {
                    Button { model.answerEggAsk(true) } label: { pill("Make an egg", tint: rose) }
                        .buttonStyle(.plain)
                    Button { model.answerEggAsk(false) } label: { pill("Not now", tint: Color.gray) }
                        .buttonStyle(.plain)
                }
            }
        }
        if model.family.findNearby {
            ForEach(nearby.friends) { friend in
                HStack(spacing: 12) {
                    Circle()
                        .fill(LinearGradient(colors: [swatch(friend.profile.hue(0)), swatch(friend.profile.hue(1))],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(friend.profile.name)
                            .font(.system(.body, design: .rounded, weight: .bold))
                        Text(model.visitorSlotHolds(friend.id) ? "Visiting now" : "Nearby")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button("Invite over") { model.invite(friend) }
                        Button("Ask for an egg") { model.askForEgg(friend) }
                            .disabled(model.cuddleBlocker(needsPartner: false) != nil)
                    } label: {
                        Text("Play")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
            }
            if nearby.friends.isEmpty, nearby.isRunning {
                Text("Nobody yet. Friends need Find nearby friends on, with Symbiotic open.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func pill(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.system(.subheadline, design: .rounded, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(tint, in: Capsule())
    }

    private func swatch(_ hue: Double) -> Color {
        var h = hue.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return Color(hue: h / 360, saturation: 0.45, brightness: 0.96)
    }
}
