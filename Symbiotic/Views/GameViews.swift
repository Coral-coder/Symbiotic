import SwiftUI

/// The sheets the home screen can open.
enum HomeSheet: String, Identifiable {
    case games, wardrobe, island, guide, goals
    var id: String { rawValue }
}

private let gold = Color(hue: 0.13, saturation: 0.7, brightness: 1.0)
private let rose = Color(hue: 0.96, saturation: 0.55, brightness: 0.98)
private let sour = Color(hue: 0.8, saturation: 0.6, brightness: 0.75)
private let leaf = Color(hue: 0.33, saturation: 0.5, brightness: 0.85)
private let sky = Color(hue: 0.56, saturation: 0.55, brightness: 0.96)

private func gameTint(_ game: MiniGame) -> Color {
    Color(hue: game.hue, saturation: 0.5, brightness: 0.95)
}

// MARK: - While a game runs

/// HUD overlay for Berry Rush, Hide and Seek, Butterfly Flutter, and Pond Fishing.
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
                ComboBadge(combo: model.combo, multiplier: multiplier)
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
                    Text("Catch them before they spoil. Every 5 in a row boosts your multiplier.")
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

private struct FlutterHUD: View {
    let model: GameModel

    private var multiplier: Int { min(4, 1 + model.combo / 4) }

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
                    Text("BUTTERFLIES")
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
                ComboBadge(combo: model.combo, multiplier: multiplier)
                    .transition(.scale.combined(with: .opacity))
            }

            Spacer(minLength: 0)

            if model.clock > 34 {
                VStack(spacing: 6) {
                    Text("Tap a butterfly or glowing ring to dash & leap!")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center)
                    Text("Golden Rainbow Swallowtails score 5x and unlock in your Field Guide.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(14)
                .frame(maxWidth: 360)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .animation(.spring(duration: 0.35), value: model.combo >= 2)
        .animation(.easeInOut(duration: 0.4), value: model.clock > 34)
    }
}

private struct FishHUD: View {
    let model: GameModel

    private var statusText: String {
        switch model.seekPhase {
        case 1: return "SPLASH! TAP NOW!"
        case 2: return model.fishLastCatch.isEmpty ? "Caught one!" : "Caught \(model.fishLastCatch)!"
        case 3: return "It slipped away..."
        default: return "Wait for the big splash..."
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                Pill(symbol: "drop.fill", text: "Cast \(max(1, model.seekRound)) of \(max(1, model.seekRounds))", tint: sky)
                Spacer()
                VStack(spacing: 0) {
                    Text("\(model.score)")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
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

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Image(systemName: model.seekPhase == 1 ? "exclamationmark.circle.fill" : (model.seekPhase == 2 ? "sparkles" : "water.waves"))
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(model.seekPhase == 1 ? Color.black.opacity(0.8) : (model.seekPhase == 2 ? gold : sky))
                Text(statusText)
                    .font(.system(model.seekPhase == 1 ? .title3 : .subheadline, design: .rounded, weight: .heavy))
                    .foregroundStyle(model.seekPhase == 1 ? Color.black.opacity(0.85) : .primary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                model.seekPhase == 1
                    ? AnyShapeStyle(gold)
                    : AnyShapeStyle(.ultraThinMaterial),
                in: Capsule()
            )
            .scaleEffect(model.seekPhase == 1 ? 1.1 : 1.0)
            .shadow(color: model.seekPhase == 1 ? gold.opacity(0.6) : .clear, radius: 12)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: model.seekPhase)
            .allowsHitTesting(false)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 22)
    }
}

private struct ComboBadge: View {
    let combo: Int
    let multiplier: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "flame.fill")
                .foregroundStyle(Color.orange)
            Text("\(combo) in a row")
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
                Text("Bubble is scurrying behind a bush or rock")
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
        if model.clock >= 22 { return "He's hopping and giggling so you can spot him!" }
        if model.clock >= 7 { return "Listen for giggles (louder when facing him!) and music notes" }
        return "Look behind bushes and rocks, then tap him. Drag to look around."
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
            .font(.system(size: popup.text.count > 6 ? 22 : (popup.kind == .gold ? 34 : 28), weight: .heavy, design: .rounded))
            .foregroundStyle(color)
            .shadow(color: Color.black.opacity(0.5), radius: 3, y: 2)
            .scaleEffect(popped ? 1 : 0.4)
            .offset(y: risen ? -82 : -10)
            .opacity(faded ? 0 : 1)
            .onAppear {
                withAnimation(.spring(duration: 0.3, bounce: 0.5)) { popped = true }
                withAnimation(.easeOut(duration: 1.2)) { risen = true }
                withAnimation(.easeIn(duration: 0.45).delay(0.7)) { faded = true }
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
                    Stat(symbol: "sparkles", tint: sky, value: "+\(result.xp)", label: "XP")
                    switch result.game {
                    case .rush, .flutter:
                        Stat(symbol: "flame.fill", tint: Color.orange, value: "\(result.bestCombo)", label: "best streak")
                    case .seek:
                        Stat(symbol: "eye.fill", tint: leaf, value: "\(result.rounds)", label: "rounds")
                    case .fish:
                        Stat(symbol: "fish.fill", tint: sky, value: "\(result.caught)/\(result.rounds)", label: "caught")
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

// MARK: - Level badge & Icon button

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
        .frame(width: 54, height: 54)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(progress.level), \(into) of \(needed) XP")
    }
}

struct RoundIconButton: View {
    let symbol: String
    let label: String
    var count: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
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
            VStack(alignment: .leading, spacing: 14) {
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
        let best = model.progress.bestScore(for: game)
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 14) {
                Image(systemName: game.symbol)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 52, height: 52)
                    .background(gameTint(game), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    HStack(spacing: 8) {
                        Text(best > 0 ? "Best \(best)" : "New!")
                            .font(.system(.footnote, design: .rounded, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text("• \(game.trainsStat)")
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(gameTint(game))
                    }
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
                    .padding(.vertical, 12)
                    .background(gameTint(game), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Wardrobe (Hats, Body Patterns & Colors)

struct WardrobeSheet: View {
    let model: GameModel
    let creature: Creature

    private let columns = [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11),
                           GridItem(.flexible(), spacing: 11)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Wardrobe & Look")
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

                // Hats
                Text("Hats")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                LazyVGrid(columns: columns, spacing: 11) {
                    noneHatCell
                    ForEach(Hat.allCases) { hat in
                        hatCell(hat)
                    }
                }

                // Body Patterns
                Text("Jelly Patterns")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                LazyVGrid(columns: columns, spacing: 11) {
                    ForEach(BodyPattern.allCases) { pat in
                        patternCell(pat)
                    }
                }

                // Colors
                Text("Jelly Colors")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                HStack(spacing: 12) {
                    ForEach(CreaturePalette.all) { pal in
                        let active = abs(creature.hue - pal.hue) < 2 && abs((creature.hue2 ?? 0) - pal.hue2) < 2
                        Button {
                            model.changePalette(pal)
                        } label: {
                            Circle()
                                .fill(LinearGradient(
                                    colors: [
                                        Color(hue: pal.hue / 360, saturation: 0.45, brightness: 0.96),
                                        Color(hue: pal.hue2 / 360, saturation: 0.45, brightness: 0.96),
                                    ],
                                    startPoint: .top, endPoint: .bottom))
                                .frame(width: 40, height: 40)
                                .overlay(
                                    Circle().strokeBorder(active ? gold : Color.white.opacity(0.6), lineWidth: active ? 3 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(pal.name)
                    }
                }
            }
            .padding(20)
        }
    }

    private var noneHatCell: some View {
        let worn = model.progress.wornHat == 0
        return Button {
            model.wear(nil)
        } label: {
            tile(symbol: "circle.dashed", title: "No hat", detail: worn ? "Wearing" : "Take off",
                 highlighted: worn, dimmed: false)
        }
        .buttonStyle(.plain)
    }

    private func hatCell(_ hat: Hat) -> some View {
        let owned = model.progress.ownedHats.contains(hat.rawValue)
        let worn = model.progress.wornHat == hat.rawValue
        let unlocked = model.progress.level >= hat.level
        let affordable = creature.points >= hat.price
        let detail = worn ? "Wearing" : (owned ? "Wear" : (!unlocked ? "Lv \(hat.level)" : "\(hat.price)★"))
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
    }

    private func patternCell(_ pat: BodyPattern) -> some View {
        let owned = model.progress.ownedPatterns.contains(pat.rawValue) || pat.price == 0
        let worn = model.progress.wornPattern == pat.rawValue
        let unlocked = model.progress.level >= pat.level
        let affordable = creature.points >= pat.price
        let detail = worn ? "Wearing" : (owned ? "Wear" : (!unlocked ? "Lv \(pat.level)" : "\(pat.price)★"))
        return Button {
            if owned {
                model.wear(pat)
            } else if unlocked && affordable {
                model.buy(pat)
            }
        } label: {
            tile(symbol: unlocked || owned ? pat.symbol : "lock.fill", title: pat.title, detail: detail,
                 highlighted: worn, dimmed: !owned && !(unlocked && affordable))
        }
        .buttonStyle(.plain)
    }

    private func tile(symbol: String, title: String, detail: String, highlighted: Bool, dimmed: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(highlighted ? gold : .primary)
                .frame(height: 30)
            Text(title)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(highlighted ? 0.12 : 0.06),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(gold, lineWidth: highlighted ? 2.5 : 0)
        )
        .opacity(dimmed ? 0.5 : 1)
    }
}

// MARK: - Island Builder (6 Buildable 3D Landmarks)

struct IslandBuilderSheet: View {
    let model: GameModel
    let creature: Creature

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Island Builder")
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                        Text("Build cozy 3D landmarks on \(creature.name)'s island.")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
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

                ForEach(IslandLandmark.allCases) { landmark in
                    row(landmark)
                }
            }
            .padding(20)
        }
    }

    private func row(_ landmark: IslandLandmark) -> some View {
        let built = model.progress.has(landmark)
        let unlocked = model.progress.level >= landmark.level
        let affordable = creature.points >= landmark.price

        return HStack(spacing: 12) {
            Image(systemName: built ? "checkmark.circle.fill" : (unlocked ? landmark.symbol : "lock.fill"))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(built ? leaf : (unlocked ? gold : .secondary))
                .frame(width: 46, height: 46)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(landmark.title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Text(landmark.blurb)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if built {
                Text("Built")
                    .font(.system(.caption, design: .rounded, weight: .heavy))
                    .foregroundStyle(leaf)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(leaf.opacity(0.14), in: Capsule())
            } else if !unlocked {
                Text("Lv \(landmark.level)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    model.build(landmark)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("\(landmark.price)")
                            .font(.system(.subheadline, design: .rounded, weight: .heavy))
                            .monospacedDigit()
                    }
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
        .background(Color.primary.opacity(built ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Field Guide & Creature Stats

struct FieldGuideSheet: View {
    let model: GameModel
    let creature: Creature

    var body: some View {
        let foundCount = model.progress.uniqueDiscoveries
        let totalCount = DiscoveryItem.all.count
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Creature Profile & Training Stats
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(creature.name)
                                .font(.system(.title2, design: .rounded, weight: .heavy))
                            Text("\(model.progress.stage.title) • \((creature.personality ?? .curious).rawValue.capitalized)")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        LevelBadge(progress: model.progress)
                    }
                    Text(model.progress.stage.perk)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Fact(symbol: "hare.fill", tint: rose, value: "\(creature.speed)", label: "Speed")
                        Fact(symbol: "arrow.up.circle.fill", tint: sky, value: "\(creature.strength)", label: "Bounce")
                        Fact(symbol: "sparkles", tint: gold, value: "\(creature.vitality)", label: "Charm")
                    }
                }
                .padding(16)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, 8)

                // Field Guide Progress
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Island Field Guide")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                        Spacer()
                        Text("\(foundCount) / \(totalCount)")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(gold)
                            .monospacedDigit()
                    }
                    ProgressView(value: Double(foundCount), total: Double(max(1, totalCount)))
                        .tint(gold)
                    Text("Tap shiny spots on the island, use the Sniff trick, chase butterflies, and go Pond Fishing to discover every entry!")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                ForEach(DiscoveryCategory.allCases) { category in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(category.rawValue, systemImage: category.symbol)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                        let items = DiscoveryItem.all.filter { $0.category == category }
                        ForEach(items) { item in
                            discoveryRow(item)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func discoveryRow(_ item: DiscoveryItem) -> some View {
        let count = model.progress.discoveries[item.id] ?? 0
        let discovered = count > 0
        return HStack(spacing: 12) {
            Image(systemName: discovered ? item.symbol : "questionmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(discovered ? (item.rare ? gold : leaf) : .secondary)
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(discovered ? item.name : "???")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                    if item.rare {
                        Text("RARE")
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.black.opacity(0.75))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(gold))
                    }
                }
                Text(discovered ? item.note : "Not yet discovered on the island.")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if discovered {
                Text("x\(count)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(10)
        .background(Color.primary.opacity(discovered ? 0.06 : 0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(discovered ? 1 : 0.65)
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

                HStack(spacing: 8) {
                    Fact(symbol: "flame.fill", tint: Color.orange, value: "\(progress.streak)", label: "streak")
                    Fact(symbol: "cloud.rain.fill", tint: gameTint(.rush), value: "\(progress.bestRush)", label: "Rush")
                    Fact(symbol: "sparkles", tint: gameTint(.flutter), value: "\(progress.bestFlutter)", label: "Flutter")
                    Fact(symbol: "drop.fill", tint: gameTint(.fish), value: "\(progress.bestFish)", label: "Fish")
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
