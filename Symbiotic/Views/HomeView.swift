import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Creature.birthday, order: .reverse) private var creatures: [Creature]
    @AppStorage("activeCreatureID") private var activeCreatureIDString: String = ""
    @State private var model = GameModel()
    @State private var sheet: HomeSheet?

    private var activeCreature: Creature? {
        if let id = UUID(uuidString: activeCreatureIDString),
           let match = creatures.first(where: { $0.id == id }) {
            return match
        }
        return creatures.first
    }

    var body: some View {
        ZStack {
            EngineContainer(creature: activeCreature, model: model)
                .ignoresSafeArea()

            if let creature = activeCreature {
                if model.activeGame == nil && model.results == nil {
                    CareHUD(creature: creature, model: model) {
                        CuteAudio.shared.uiTap()
                        sheet = $0
                    }
                    .transition(.opacity)
                }
                GameHUD(model: model)
                if let result = model.results {
                    ResultsCard(result: result, model: model)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                PopupLayer(popups: model.popups)
                    .ignoresSafeArea()
                if let banner = model.banner {
                    BannerView(banner: banner)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            } else {
                AdoptionOverlay(model: model) { name, palette in
                    adopt(name: name, palette: palette)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: activeCreature?.id)
        .animation(.easeInOut(duration: 0.3), value: model.activeGame)
        .animation(.spring(duration: 0.45), value: model.results)
        .animation(.spring(duration: 0.4), value: model.banner)
        .animation(.spring(duration: 0.35), value: model.thought)
        .animation(.spring(duration: 0.3), value: model.showTricks)
        .sheet(item: $sheet) { which in
            Group {
                switch which {
                case .games:
                    GamesSheet(model: model, name: activeCreature?.name ?? "Bubble")
                case .wardrobe:
                    if let creature = activeCreature {
                        WardrobeSheet(model: model, creature: creature)
                    }
                case .island:
                    if let creature = activeCreature {
                        IslandBuilderSheet(model: model, creature: creature)
                    }
                case .guide:
                    if let creature = activeCreature {
                        FieldGuideSheet(model: model, creature: creature)
                    }
                case .goals:
                    GoalsSheet(model: model, name: activeCreature?.name ?? "Bubble")
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            model.bind(creature: activeCreature, context: modelContext)
            if activeCreature != nil {
                NotificationService.shared.requestPermissions()
            }
        }
        .onChange(of: activeCreature?.id) { _, _ in
            model.bind(creature: activeCreature, context: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            model.scenePhaseChanged(phase)
        }
    }

    private func adopt(name: String, palette: CreaturePalette) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let creature = Creature(
            name: trimmed.isEmpty ? "Bubble" : trimmed,
            hue: palette.hue,
            hue2: palette.hue2,
            hue3: palette.hue3,
            pattern: .plain,
            shape: .blob
        )
        // Give new friends a small starter pouch of stars so they can play right away.
        creature.points = 30
        creature.worldSeed = Int(model.adoptionSeed)
        modelContext.insert(creature)
        try? modelContext.save()
        activeCreatureIDString = creature.id.uuidString
        CuteAudio.shared.celebrate()
        NotificationService.shared.requestPermissions()
    }
}

// MARK: - Adoption

private struct AdoptionOverlay: View {
    let model: GameModel
    let onAdopt: (String, CreaturePalette) -> Void

    @State private var name = "Bubble"
    @State private var selected = CreaturePalette.all[0]
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Text("Meet your new friend")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    Text("Pick a name and a color.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                TextField("Name", text: $name)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 16)
                    .background(Color.white.opacity(0.35), in: Capsule())
                    .onSubmit { nameFocused = false }

                HStack(spacing: 12) {
                    ForEach(CreaturePalette.all) { palette in
                        Button {
                            selected = palette
                            CuteAudio.shared.uiTap()
                        } label: {
                            Circle()
                                .fill(LinearGradient(
                                    colors: [swatchColor(palette.hue), swatchColor(palette.hue2)],
                                    startPoint: .top, endPoint: .bottom))
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: selected == palette ? 3 : 0)
                                )
                                .shadow(color: Color.black.opacity(0.12), radius: 3, y: 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(palette.name)
                        .accessibilityAddTraits(selected == palette ? .isSelected : [])
                    }
                }

                Button {
                    nameFocused = false
                    onAdopt(name, selected)
                } label: {
                    Text("Adopt")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: [swatchColor(selected.hue), swatchColor(selected.hue2)],
                                startPoint: .leading, endPoint: .trailing),
                            in: Capsule())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .onAppear { model.preview(selected) }
        .onChange(of: selected) { _, palette in
            model.preview(palette)
        }
    }

    private func swatchColor(_ hue: Double) -> Color {
        Color(hue: hue / 360, saturation: 0.45, brightness: 0.96)
    }
}

// MARK: - Care HUD

private struct CareHUD: View {
    let creature: Creature
    let model: GameModel
    let open: (HomeSheet) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    nameBadge
                    if model.showFPS {
                        Text(String(format: "%.0f fps", model.fps))
                            .font(.system(.caption2, design: .monospaced, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        NeedMeter(label: "Food", symbol: "leaf.fill", value: creature.hunger,
                                  tint: Color(hue: 0.33, saturation: 0.45, brightness: 0.85))
                        NeedMeter(label: "Energy", symbol: "bolt.fill", value: creature.energy,
                                  tint: Color(hue: 0.13, saturation: 0.5, brightness: 0.98))
                        NeedMeter(label: "Joy", symbol: "heart.fill", value: creature.happiness,
                                  tint: Color(hue: 0.94, saturation: 0.4, brightness: 0.98))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if let thought = model.thought {
                        HStack(spacing: 6) {
                            Image(systemName: "bubble.left.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color(hue: 0.94, saturation: 0.45, brightness: 0.95))
                            Text(thought)
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .frame(maxWidth: 210, alignment: .leading)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .transition(.scale(scale: 0.85, anchor: .topLeading).combined(with: .opacity))
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 8) {
                        RoundIconButton(
                            symbol: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            label: model.isMuted ? "Unmute sound" : "Mute sound"
                        ) {
                            model.toggleMute()
                        }
                        Button {
                            open(.goals)
                        } label: {
                            LevelBadge(progress: model.progress)
                        }
                        .buttonStyle(.plain)
                    }
                    if model.progress.streak > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.orange)
                            Text("\(model.progress.streak)")
                                .font(.system(.footnote, design: .rounded, weight: .bold))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(model.progress.streak) day streak")
                    }
                    RoundIconButton(symbol: "checklist", label: "Goals", count: model.progress.goalsReady) {
                        open(.goals)
                    }
                    RoundIconButton(symbol: "house.fill", label: "Island Builder") {
                        open(.island)
                    }
                    RoundIconButton(symbol: "tshirt.fill", label: "Wardrobe") {
                        open(.wardrobe)
                    }
                    RoundIconButton(symbol: "book.closed.fill", label: "Field Guide") {
                        open(.guide)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer(minLength: 0)

            if model.showTricks && !model.isSleeping {
                tricksTray
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            actionBar
                .padding(.bottom, 10)
        }
    }

    private var nameBadge: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(creature.name)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .lineLimit(1)
                Text(model.progress.stage.title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 3) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hue: 0.13, saturation: 0.6, brightness: 0.95))
                Text("\(creature.points)")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(creature.points) stars")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture {
            open(.guide)
        }
        .onLongPressGesture {
            model.showFPS.toggle()
        }
    }

    private var tricksTray: some View {
        HStack(spacing: 10) {
            ForEach(Trick.allCases) { trick in
                let unlocked = model.progress.level >= trick.unlockLevel
                Button {
                    model.doTrick(trick)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: unlocked ? trick.symbol : "lock.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(unlocked ? Color.white : Color.secondary)
                            .frame(width: 38, height: 38)
                            .background(
                                Circle().fill(unlocked ? Color(hue: 0.84, saturation: 0.45, brightness: 0.95) : Color.white.opacity(0.25))
                            )
                        Text(unlocked ? trick.title : "Lv \(trick.unlockLevel)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(unlocked ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!unlocked)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
    }

    private var actionBar: some View {
        HStack(spacing: 11) {
            ActionButton(title: "Feed", symbol: "leaf.fill",
                         tint: Color(hue: 0.33, saturation: 0.42, brightness: 0.88),
                         enabled: !model.isSleeping) {
                model.feed()
            }
            ActionButton(title: "Fetch", symbol: "circle.circle.fill",
                         tint: Color(hue: 0.58, saturation: 0.42, brightness: 0.96),
                         enabled: !model.isSleeping) {
                model.play()
            }
            ActionButton(title: "Tricks", symbol: "sparkles",
                         tint: Color(hue: 0.84, saturation: 0.45, brightness: 0.95),
                         enabled: !model.isSleeping) {
                CuteAudio.shared.uiTap()
                model.showTricks.toggle()
            }
            ActionButton(title: "Games", symbol: "gamecontroller.fill",
                         tint: Color(hue: 0.96, saturation: 0.48, brightness: 0.98),
                         enabled: true) {
                open(.games)
            }
            if model.isSleeping {
                ActionButton(title: "Wake", symbol: "sun.max.fill",
                             tint: Color(hue: 0.12, saturation: 0.5, brightness: 1.0),
                             enabled: true) {
                    model.wake()
                }
            } else {
                ActionButton(title: "Rest", symbol: "moon.zzz.fill",
                             tint: Color(hue: 0.7, saturation: 0.35, brightness: 0.95),
                             enabled: true) {
                    model.rest()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

private struct NeedMeter: View {
    let label: String
    let symbol: String
    let value: Double
    let tint: Color

    private let trackWidth: CGFloat = 76

    var body: some View {
        let clamped = min(max(value, 0), 1)
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 14)
            Text(label)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.3))
                Capsule()
                    .fill(tint)
                    .frame(width: max(6, trackWidth * CGFloat(clamped)))
            }
            .frame(width: trackWidth, height: 6)
            .animation(.easeOut(duration: 0.4), value: clamped)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
    }
}

private struct ActionButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(tint))
                    .shadow(color: tint.opacity(0.45), radius: 5, y: 2)
                Text(title)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
    }
}
