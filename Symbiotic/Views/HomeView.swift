import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Creature.birthday, order: .reverse) private var creatures: [Creature]
    @AppStorage("activeCreatureID") private var activeCreatureIDString: String = ""
    @State private var model = GameModel()
    @State private var sheet: HomeSheet?
    /// The main menu shows every time the app opens, and from the menu button in the corner.
    @State private var showMenu = true
    /// Adopting another creature from the menu while one already lives here.
    @State private var adoptingNew = false
    @State private var showSettings = false
    @State private var confirmRegenerate = false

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

            if let creature = activeCreature, !adoptingNew {
                if model.activeGame == nil && model.results == nil {
                    CareHUD(creature: creature, model: model, open: { sheet = $0 }, menu: { showMenu = true })
                        .transition(.opacity)
                    if let thought = model.thought, !showMenu {
                        ThoughtBubble(text: thought)
                            .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                    }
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
            } else if !showMenu {
                AdoptionOverlay(model: model, onAdopt: { name, palette in
                    adopt(name: name, palette: palette)
                }, onCancel: adoptingNew ? {
                    adoptingNew = false
                    model.bind(creature: activeCreature, context: modelContext)
                } : nil)
                .transition(.opacity)
            }

            if showMenu {
                MainMenuView(
                    hasCreature: activeCreature != nil,
                    name: activeCreature?.name,
                    onPlay: { showMenu = false },
                    onAdopt: {
                        adoptingNew = activeCreature != nil
                        showMenu = false
                    },
                    onRegenerate: { confirmRegenerate = true },
                    onSettings: { showSettings = true })
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: showMenu)
        .animation(.easeInOut(duration: 0.35), value: adoptingNew)
        .animation(.spring(duration: 0.45), value: model.thought)
        .confirmationDialog("Give \(activeCreature?.name ?? "Bubble") a brand new island?", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("New island") { regenerateWorld() }
            Button("Keep this one", role: .cancel) {}
        } message: {
            Text("Everyone moves to a freshly grown island. The old one can't be brought back.")
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(model: model)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .animation(.easeInOut(duration: 0.35), value: activeCreature?.id)
        .animation(.easeInOut(duration: 0.3), value: model.activeGame)
        .animation(.spring(duration: 0.45), value: model.results)
        .animation(.spring(duration: 0.4), value: model.banner)
        .sheet(item: $sheet) { which in
            Group {
                switch which {
                case .games:
                    GamesSheet(model: model, name: activeCreature?.name ?? "Bubble")
                case .wardrobe:
                    if let creature = activeCreature {
                        WardrobeSheet(model: model, creature: creature)
                    }
                case .goals:
                    GoalsSheet(model: model, name: activeCreature?.name ?? "Bubble")
                case .growth:
                    if let creature = activeCreature {
                        GrowthSheet(model: model, creature: creature)
                    }
                case .family:
                    if let creature = activeCreature {
                        FamilySheet(model: model, active: creature) { member in
                            activeCreatureIDString = member.id.uuidString
                            sheet = nil
                        }
                    }
                case .island:
                    if let creature = activeCreature {
                        IslandBuilderSheet(model: model, creature: creature)
                    }
                case .guide:
                    FieldGuideSheet(model: model, name: activeCreature?.name ?? "Bubble")
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            // with more than one blob in the save, keep caring for the same one when someone new arrives
            if UUID(uuidString: activeCreatureIDString) == nil, let creature = activeCreature {
                activeCreatureIDString = creature.id.uuidString
            }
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

    private func regenerateWorld() {
        let seed = Int.random(in: 1...99_999_999)
        for member in model.household() { member.worldSeed = seed }
        activeCreature?.worldSeed = seed
        try? modelContext.save()
        model.bind(creature: activeCreature, context: modelContext)
        showMenu = false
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
        // Keep the island that was showing behind the adoption screen; a new friend joins the island everyone lives on.
        creature.worldSeed = adoptingNew ? Int(model.worldSeed(for: activeCreature)) : Int(model.adoptionSeed)
        adoptingNew = false
        modelContext.insert(creature)
        try? modelContext.save()
        activeCreatureIDString = creature.id.uuidString
        NotificationService.shared.requestPermissions()
    }
}

// MARK: - Adoption

private struct AdoptionOverlay: View {
    let model: GameModel
    let onAdopt: (String, CreaturePalette) -> Void
    var onCancel: (() -> Void)? = nil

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
                        .accessibilityLabel("Color \(palette.id + 1)")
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

                if let onCancel {
                    Button("Not now", action: onCancel)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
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
    let menu: () -> Void

    @State private var showTricks = false

    var body: some View {
        GeometryReader { geo in
            let narrow = geo.size.width < 390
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
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 10) {
                        HStack(spacing: 8) {
                            RoundIconButton(
                                symbol: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                label: model.isMuted ? "Unmute" : "Mute"
                            ) {
                                model.toggleMute()
                            }
                            RoundIconButton(symbol: "line.3.horizontal", label: "Menu", action: menu)
                        }
                        HStack(spacing: 8) {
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
                            Button {
                                open(.goals)
                            } label: {
                                LevelBadge(progress: model.progress)
                            }
                            .buttonStyle(.plain)
                        }
                        HStack(spacing: 8) {
                            RoundIconButton(symbol: "checklist", label: "Goals", count: model.progress.goalsReady) {
                                open(.goals)
                            }
                            RoundIconButton(symbol: "tshirt.fill", label: "Wardrobe") {
                                open(.wardrobe)
                            }
                        }
                        HStack(spacing: 8) {
                            RoundIconButton(symbol: "house.fill", label: "Island Decor") {
                                open(.island)
                            }
                            RoundIconButton(symbol: "book.closed.fill", label: "Field Guide") {
                                open(.guide)
                            }
                        }
                        HStack(spacing: 8) {
                            RoundIconButton(symbol: "leaf.fill", label: "Growth") {
                                open(.growth)
                            }
                            RoundIconButton(symbol: "heart.circle.fill", label: "Family", count: model.familyBadge) {
                                open(.family)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer(minLength: 0)

                if showTricks && !model.isSleeping {
                    tricksTray
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                actionBar(narrow: narrow)
                    .padding(.bottom, 10)
            }
            .animation(.spring(duration: 0.3, bounce: 0.3), value: showTricks)
        }
    }

    private var tricksTray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Trick.allCases) { trick in
                    Button {
                        model.performTrick(trick)
                        showTricks = false
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: trick.symbol)
                                .font(.system(size: 13, weight: .bold))
                            Text(trick.title)
                                .font(.system(.caption, design: .rounded, weight: .bold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: 460)
    }

    private var nameBadge: some View {
        HStack(spacing: 10) {
            Text(creature.name)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .lineLimit(1)
            HStack(spacing: 3) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hue: 0.13, saturation: 0.6, brightness: 0.95))
                Text("\(creature.points)")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(creature.points) points")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .contentShape(Capsule())
        .onLongPressGesture {
            model.showFPS.toggle()
        }
    }

    private func actionBar(narrow: Bool) -> some View {
        let size: CGFloat = narrow ? 46 : 50
        return HStack(spacing: narrow ? 8 : 14) {
            ActionButton(title: "Feed", symbol: "leaf.fill",
                         tint: Color(hue: 0.33, saturation: 0.4, brightness: 0.9),
                         enabled: !model.isSleeping, size: size) {
                model.feed()
            }
            ActionButton(title: "Ball", symbol: "circle.circle.fill",
                         tint: Color(hue: 0.58, saturation: 0.4, brightness: 0.98),
                         enabled: !model.isSleeping, size: size) {
                model.play()
            }
            ActionButton(title: "Tricks", symbol: "sparkles",
                         tint: Color(hue: 0.11, saturation: 0.55, brightness: 0.98),
                         enabled: !model.isSleeping, size: size) {
                showTricks.toggle()
            }
            ActionButton(title: "Games", symbol: "gamecontroller.fill",
                         tint: Color(hue: 0.96, saturation: 0.45, brightness: 0.98),
                         enabled: true, size: size) {
                showTricks = false
                open(.games)
            }
            if model.isSleeping {
                ActionButton(title: "Wake", symbol: "sun.max.fill",
                             tint: Color(hue: 0.12, saturation: 0.5, brightness: 1.0),
                             enabled: true, size: size) {
                    model.wake()
                }
            } else {
                ActionButton(title: "Rest", symbol: "moon.zzz.fill",
                             tint: Color(hue: 0.7, saturation: 0.35, brightness: 0.95),
                             enabled: true, size: size) {
                    showTricks = false
                    model.rest()
                }
            }
        }
        .padding(.horizontal, narrow ? 12 : 16)
        .padding(.vertical, 10)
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
    var size: CGFloat = 50
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: size >= 50 ? 20 : 18, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: size, height: size)
                    .background(Circle().fill(tint))
                    .shadow(color: tint.opacity(0.45), radius: 6, y: 2)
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
