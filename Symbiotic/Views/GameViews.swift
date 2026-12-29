import SwiftUI

/// The sheets the home screen can open.
enum HomeSheet: String, Identifiable {
    case games, wardrobe, goals, growth, family, island, guide
    var id: String { rawValue }
}

private let gold = Color(hue: 0.13, saturation: 0.7, brightness: 1.0)
private let rose = Color(hue: 0.96, saturation: 0.55, brightness: 0.98)
private let sour = Color(hue: 0.8, saturation: 0.6, brightness: 0.75)
private let leaf = Color(hue: 0.33, saturation: 0.5, brightness: 0.85)

private func gameTint(_ game: MiniGame) -> Color {
    Color(hue: game.hue, saturation: 0.5, brightness: 0.95)
}

// MARK: - While a game runs

/// HUD overlay for whichever mini-game is running.
struct GameHUD: View {
    let model: GameModel

    var body: some View {
        switch model.activeGame {
        case .rush:
            RushHUD(model: model)
        case .seek:
            SeekHUD(model: model)
        case .flutter:
            FlutterHUD(model: model)
        case .fish:
            FishHUD(model: model)
        case nil:
            EmptyView()
        }
    }
}

private struct RushHUD: View {
    let model: GameModel

    private var multiplier: Int { min(4, 1 + model.combo / 5) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top) {
                Pill(symbol: "timer", text: String(format: "0:%02d", max(0, model.clock)),
                     tint: model.clock <= 5 ? rose : .primary)
                    .scaleEffect(model.clock <= 5 ? 1.08 : 1)
                    .animation(.spring(duration: 0.25), value: model.clock)
                Spacer()
                VStack(spacing: 0) {
                    Text("\(model.score)")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(model.score)))
                        .animation(.snappy, value: model.score)
                    Text("SCORE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer()
                CloseButton { model.stopGame() }
            }

            if model.combo >= 2 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(Color.orange)
                    Text("\(model.combo) in a row")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                    if multiplier > 1 {
                        Text("x\(multiplier)")
                            .font(.system(.subheadline, design: .rounded, weight: .heavy))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(gold))
                            .foregroundStyle(Color.black.opacity(0.75))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.scale.combined(with: .opacity))
            }

            Spacer(minLength: 0)

            if model.clock > 39 {
                VStack(spacing: 10) {
                    Text("Tap the ground to send Bubble after the berries")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        Legend(color: Color(hue: 0.99, saturation: 0.75, brightness: 0.85), text: "+1")
                        Legend(color: gold, text: "+5")
                        Legend(color: sour, text: "-3")
                    }
                    Text("Catch them before they spoil. Every 5 in a row adds to your multiplier.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                .frame(maxWidth: 360)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .animation(.spring(duration: 0.35), value: model.combo >= 2)
        .animation(.easeInOut(duration: 0.4), value: model.clock > 39)
    }
}

private struct Legend: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
            Text(text)
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
    }
}

private struct SeekHUD: View {
    let model: GameModel

    var body: some View {
        ZStack {
            if model.seekPhase == 0 {
                countdown
                    .transition(.opacity)
            } else {
                searchBar
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: model.seekPhase == 0)
    }

    /// Covers the island while Bubble hides.
    private var countdown: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: 0.62, saturation: 0.55, brightness: 0.22),
                                    Color(hue: 0.75, saturation: 0.5, brightness: 0.14)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Round \(max(1, model.seekRound)) of \(model.seekRounds)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                Image(systemName: "eyes")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                Text("Close your eyes!")
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .foregroundStyle(Color.white)
                Text("\(max(1, model.clock))")
                    .font(.system(size: 96, weight: .heavy, design: .rounded))
                    .foregroundStyle(gold)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: model.clock)
                Text("Bubble is finding a place to hide")
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            VStack {
                HStack {
                    Spacer()
                    CloseButton { model.stopGame() }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .contentShape(Rectangle())
    }

    private var searchBar: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top) {
                Pill(symbol: "flag.fill", text: "\(max(1, model.seekRound)) of \(model.seekRounds)", tint: .primary)
                Spacer()
                VStack(spacing: 2) {
                    Text(model.seekPhase == 2 ? "Found him!" : "Find Bubble!")
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                    Text(model.seekPhase == 2 ? "Score \(model.score)" : "\(model.clock)s")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer()
                CloseButton { model.stopGame() }
            }
            Spacer(minLength: 0)
            if model.seekPhase == 1 {
                Text(hint)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var hint: String {
        if model.clock >= 22 { return "He's hopping so you can spot him!" }
        if model.clock >= 8 { return "Listen closely for his giggles and look for music notes!" }
        return "Look behind bushes and rocks, then tap him. Drag to look around."
    }
}

private struct FlutterHUD: View {
    let model: GameModel

    private var multiplier: Int { min(4, 1 + model.combo / 4) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top) {
                Pill(symbol: "timer", text: String(format: "0:%02d", max(0, model.clock)),
                     tint: model.clock <= 5 ? rose : .primary)
                Spacer()
                VStack(spacing: 0) {
                    Text("\(model.score)")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(model.score)))
                        .animation(.snappy, value: model.score)
                    Text("FLUTTER")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer()
                CloseButton { model.stopGame() }
            }
            if model.combo >= 2 {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(gold)
                    Text("\(model.combo) streak")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                    if multiplier > 1 {
                        Text("x\(multiplier)")
                            .font(.system(.subheadline, design: .rounded, weight: .heavy))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(gold))
                            .foregroundStyle(Color.black.opacity(0.75))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
            }
            Spacer(minLength: 0)
            if model.clock > 32 {
                Text("Tap butterflies or their rings to dash and catch them!")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
    }
}

private struct FishHUD: View {
    let model: GameModel

    private var promptTitle: String {
        switch model.fishPhase {
        case 1: return "TAP NOW! BITE!"
        case 2: return "Nice catch!"
        case 3: return "It got away!"
        default: return "Wait for the splash..."
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                Pill(symbol: "fish.fill", text: "\(max(1, model.fishRound)) of \(model.fishRounds)", tint: .primary)
                Spacer()
                VStack(spacing: 0) {
                    Text("\(model.score)")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                    Text("SCORE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18).padding(.vertical, 6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer()
                CloseButton { model.stopGame() }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: model.fishPhase == 1 ? "exclamationmark.circle.fill" : "water.waves")
                    .font(.system(size: 18, weight: .bold))
                Text(promptTitle)
                    .font(.system(.headline, design: .rounded, weight: .heavy))
            }
            .foregroundStyle(model.fishPhase == 1 ? Color.black.opacity(0.85) : .primary)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(
                model.fishPhase == 1
                    ? AnyShapeStyle(gold)
                    : AnyShapeStyle(.ultraThinMaterial),
                in: Capsule()
            )
            .scaleEffect(model.fishPhase == 1 ? 1.1 : 1.0)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: model.fishPhase)
            .allowsHitTesting(false)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 22)
    }
}

private struct Pill: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
            Text(text)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

private struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop the game")
    }
}

// MARK: - Score popups

/// The "+5"s that float up from Bubble. Ignores touches.
struct PopupLayer: View {
    let popups: [ScorePopup]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(popups) { popup in
                PopupLabel(popup: popup)
                    .position(popup.point)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct PopupLabel: View {
    let popup: ScorePopup
    @State private var popped = false
    @State private var risen = false
    @State private var faded = false

    private var color: Color {
        switch popup.kind {
        case .good: return Color.white
        case .gold: return gold
        case .bad: return Color(hue: 0.8, saturation: 0.45, brightness: 1.0)
        }
    }

    var body: some View {
        Text(popup.text)
            .font(.system(size: popup.kind == .gold ? 36 : 30, weight: .heavy, design: .rounded))
            .foregroundStyle(color)
            .shadow(color: Color.black.opacity(0.45), radius: 3, y: 2)
            .scaleEffect(popped ? 1 : 0.4)
            .offset(y: risen ? -80 : -10)
            .opacity(faded ? 0 : 1)
            .onAppear {
                withAnimation(.spring(duration: 0.3, bounce: 0.5)) { popped = true }
                withAnimation(.easeOut(duration: 1.1)) { risen = true }
                withAnimation(.easeIn(duration: 0.45).delay(0.6)) { faded = true }
            }
    }
}

// MARK: - Results

struct ResultsCard: View {
    let result: GameResult
    let model: GameModel

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                if result.newBest {
                    Label("New best!", systemImage: "trophy.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(gold))
                }
                Text(result.game.title)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(result.score)")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Text("Best \(result.best)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Stat(symbol: "star.fill", tint: gold, value: "+\(result.stars)", label: "stars")
                    Stat(symbol: "sparkles", tint: Color(hue: 0.55, saturation: 0.5, brightness: 1.0),
                         value: "+\(result.xp)", label: "XP")
                    switch result.game {
                    case .rush, .flutter:
                        Stat(symbol: "flame.fill", tint: Color.orange, value: "\(result.bestCombo)", label: "best streak")
                    case .fish:
                        Stat(symbol: "fish.fill", tint: gameTint(.fish), value: "\(result.caught)", label: "caught")
                    case .seek:
                        Stat(symbol: "eye.fill", tint: leaf, value: "\(result.rounds)", label: "rounds")
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        model.closeResults()
                    } label: {
                        Text("Done")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.35), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        model.start(result.game)
                    } label: {
                        Text("Play again")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(gameTint(result.game), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }
}

private struct Stat: View {
    let symbol: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.headline, design: .rounded, weight: .heavy))
                .monospacedDigit()
            Text(label)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Banner

struct BannerView: View {
    let banner: Banner

    var body: some View {
        VStack {
            HStack(spacing: 12) {
                Image(systemName: banner.symbol)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(gold)
                VStack(alignment: .leading, spacing: 1) {
                    Text(banner.title)
                        .font(.system(.headline, design: .rounded, weight: .heavy))
                    Text(banner.subtitle)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: Color.black.opacity(0.15), radius: 10, y: 4)
            .padding(.top, 70)
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Level badge

struct LevelBadge: View {
    let progress: PlayerProgress

    var body: some View {
        let into = progress.levelProgress.0
        let needed = progress.levelProgress.1
        let fraction = needed > 0 ? Double(into) / Double(needed) : 0
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
            Circle()
                .stroke(Color.white.opacity(0.35), lineWidth: 4)
                .padding(3)
            Circle()
                .trim(from: 0, to: max(0.02, fraction))
                .stroke(gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(3)
                .animation(.easeOut(duration: 0.6), value: fraction)
            VStack(spacing: -3) {
                Text("LV")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("\(progress.level)")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
        }
        .frame(width: 56, height: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(progress.level), \(into) of \(needed) XP")
    }
}

/// A round button with an optional count on it.
struct RoundIconButton: View {
    let symbol: String
    let label: String
    var count: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Circle().fill(rose))
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(label), \(count) ready" : label)
    }
}

// MARK: - Games sheet

struct GamesSheet: View {
    let model: GameModel
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Play with \(name)")
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                    .padding(.top, 8)
                ForEach(MiniGame.allCases) { game in
                    card(game)
                }
            }
            .padding(20)
        }
    }

    private func card(_ game: MiniGame) -> some View {
        let best = model.bestScore(for: game)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: game.symbol)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 54, height: 54)
                    .background(gameTint(game), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    Text(best > 0 ? "Best \(best)" : "Not played yet")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(game.blurb)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                dismiss()
                model.start(game)
            } label: {
                Text("Play")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(gameTint(game), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Wardrobe

struct WardrobeSheet: View {
    let model: GameModel
    let creature: Creature

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Wardrobe")
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(gold)
                        Text("\(creature.points)")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .monospacedDigit()
                    }
                }
                .padding(.top, 8)
                Text("Level up to unlock hats, then buy them with stars.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: columns, spacing: 12) {
                    noneCell
                    ForEach(Hat.allCases) { hat in
                        cell(hat)
                    }
                }
            }
            .padding(20)
        }
    }

    private var noneCell: some View {
        let worn = model.progress.wornHat == 0
        return Button {
            model.wear(nil)
        } label: {
            tile(symbol: "circle.dashed", title: "No hat", detail: worn ? "Wearing" : "Take off",
                 highlighted: worn, dimmed: false)
        }
        .buttonStyle(.plain)
    }

    private func cell(_ hat: Hat) -> some View {
        let owned = model.progress.ownedHats.contains(hat.rawValue)
        let worn = model.progress.wornHat == hat.rawValue
        let unlocked = model.progress.level >= hat.level
        let affordable = creature.points >= hat.price
        let detail: String
        if worn {
            detail = "Wearing"
        } else if owned {
            detail = "Wear"
        } else if !unlocked {
            detail = "Level \(hat.level)"
        } else {
            detail = "\(hat.price) stars"
        }
        return Button {
            if owned {
                model.wear(worn ? nil : hat)
            } else if unlocked && affordable {
                model.buy(hat)
            }
        } label: {
            tile(symbol: unlocked || owned ? hat.symbol : "lock.fill", title: hat.title, detail: detail,
                 highlighted: worn, dimmed: !owned && !(unlocked && affordable))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(hat.title), \(detail)")
    }

    private func tile(symbol: String, title: String, detail: String, highlighted: Bool, dimmed: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(highlighted ? gold : .primary)
                .frame(height: 34)
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.primary.opacity(highlighted ? 0.12 : 0.06),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(gold, lineWidth: highlighted ? 2.5 : 0)
        )
        .opacity(dimmed ? 0.5 : 1)
    }
}

// MARK: - Goals and progress

struct GoalsSheet: View {
    let model: GameModel
    let name: String

    var body: some View {
        let progress = model.progress
        let into = progress.levelProgress.0
        let needed = progress.levelProgress.1
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    LevelBadge(progress: progress)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(name) is level \(progress.level)")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                        ProgressView(value: Double(into), total: Double(max(needed, 1)))
                            .tint(gold)
                        Text("\(into) of \(needed) XP to level \(progress.level + 1)")
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)

                HStack(spacing: 10) {
                    Fact(symbol: "flame.fill", tint: Color.orange, value: "\(progress.streak)",
                         label: progress.streak == 1 ? "day streak" : "days in a row")
                    Fact(symbol: "book.closed.fill", tint: leaf,
                         value: "\(progress.discoveries.count)/\(DiscoveryItem.all.count)",
                         label: "field guide")
                    Fact(symbol: "house.fill", tint: gold,
                         value: "\(IslandLandmark.allCases.filter { progress.has($0) }.count)/\(IslandLandmark.allCases.count)",
                         label: "landmarks")
                }

                HStack(spacing: 10) {
                    Fact(symbol: "cloud.rain.fill", tint: gameTint(.rush), value: "\(progress.bestRush)",
                         label: "best Rush")
                    Fact(symbol: "eye.fill", tint: gameTint(.seek), value: "\(progress.bestSeek)",
                         label: "best Seek")
                    Fact(symbol: "sparkles", tint: gameTint(.flutter), value: "\(progress.bestFlutter)",
                         label: "best Flutter")
                    Fact(symbol: "fish.fill", tint: gameTint(.fish), value: "\(progress.bestFish)",
                         label: "best Fish")
                }

                Text("Today's goals")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                ForEach(progress.goals) { goal in
                    row(goal)
                }
                Text("New goals every day. Come back tomorrow to keep your streak going.")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    private func row(_ goal: DailyGoal) -> some View {
        HStack(spacing: 12) {
            Image(systemName: goal.claimed ? "checkmark.circle.fill" : goal.kind.symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(goal.claimed ? leaf : .primary)
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text(goal.title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                ProgressView(value: Double(goal.progress), total: Double(max(goal.target, 1)))
                    .tint(goal.done ? leaf : gold)
                Text("\(goal.progress) of \(goal.target)")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 4)
            if goal.claimed {
                Text("Done")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.secondary)
            } else if goal.done {
                Button {
                    model.claim(goal)
                } label: {
                    Text("Claim")
                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(gold))
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(gold)
                    Text("\(goal.stars)")
                        .monospacedDigit()
                }
                .font(.system(.caption, design: .rounded, weight: .bold))
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct Fact: View {
    let symbol: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .monospacedDigit()
            Text(label)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Island builder

struct IslandBuilderSheet: View {
    let model: GameModel
    let creature: Creature

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Island Decor")
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(gold)
                        Text("\(creature.points)")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .monospacedDigit()
                    }
                }
                .padding(.top, 8)
                Text("Build cozy landmarks right onto your 3D meadow. Each one unlocks a permanent perk.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)

                ForEach(IslandLandmark.allCases) { landmark in
                    landmarkRow(landmark)
                }
            }
            .padding(20)
        }
    }

    private func landmarkRow(_ landmark: IslandLandmark) -> some View {
        let built = model.progress.has(landmark)
        let affordable = creature.points >= landmark.price
        return HStack(spacing: 14) {
            Image(systemName: landmark.symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(built ? Color.white : .primary)
                .frame(width: 48, height: 48)
                .background(built ? AnyShapeStyle(leaf) : AnyShapeStyle(Color.primary.opacity(0.08)),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(landmark.title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Text(landmark.perk)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if built {
                Label("Built", systemImage: "checkmark.circle.fill")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(leaf)
            } else {
                Button {
                    model.build(landmark)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("\(landmark.price)")
                            .monospacedDigit()
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .foregroundStyle(affordable ? Color.black.opacity(0.8) : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(affordable ? gold : Color.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .disabled(!affordable)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Field guide & trainable stats

struct FieldGuideSheet: View {
    let model: GameModel
    let name: String

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10),
                           GridItem(.flexible(), spacing: 10)]

    var body: some View {
        let found = Set(model.progress.discoveries)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("\(name)'s Guide")
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                    Spacer()
                    Text("\(found.count) / \(DiscoveryItem.all.count)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.top, 8)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Companion Stats")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    ForEach(StatKind.allCases) { stat in
                        statRow(stat)
                    }
                }
                .padding(14)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                ForEach(DiscoveryItem.Category.allCases, id: \.self) { category in
                    let items = DiscoveryItem.all.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(category.rawValue)
                                .font(.system(.headline, design: .rounded, weight: .bold))
                            Spacer()
                            Text("\(items.filter { found.contains($0.id) }.count)/\(items.count)")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(items) { item in
                                discoveryTile(item, discovered: found.contains(item.id))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func statRow(_ stat: StatKind) -> some View {
        let value = model.progress.statValue(stat)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: stat.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(gold)
                Text(stat.title)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                Spacer()
                Text("\(value) / 100")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: Double(value), total: 100)
                .tint(gold)
            Text(stat.detail)
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private func discoveryTile(_ item: DiscoveryItem, discovered: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: discovered ? item.symbol : "questionmark")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(discovered ? (item.rare ? gold : leaf) : .secondary)
                .frame(height: 28)
            Text(discovered ? item.name : "???")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(discovered ? (item.rare ? "Rare" : "Found") : "Undiscovered")
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(discovered && item.rare ? gold : .secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 92)
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(discovered ? 0.08 : 0.04),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(discovered && item.rare ? gold.opacity(0.7) : .clear, lineWidth: 1.5)
        )
        .opacity(discovered ? 1 : 0.6)
    }
}
