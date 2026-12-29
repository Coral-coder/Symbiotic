import SwiftUI

// MARK: - Main menu

/// The title screen: a slowly turning pastel portal with Enter Habitat, Adopt, Regenerate World and Settings.
struct MainMenuView: View {
    let hasCreature: Bool
    let name: String?
    let onPlay: () -> Void
    let onAdopt: () -> Void
    let onRegenerate: () -> Void
    let onSettings: () -> Void

    @State private var appear = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 640
            ZStack {
                PortalBackground()
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: compact ? 24 : 46) {
                        Spacer(minLength: compact ? 12 : 24)
                        VStack(spacing: compact ? 6 : 10) {
                            Image(systemName: "leaf.fill")
                                .font(.system(size: compact ? 48 : 64))
                                .foregroundStyle(MenuColors.green)
                                .shadow(color: MenuColors.green.opacity(0.8), radius: 20)
                                .scaleEffect(appear ? 1.0 : 0.5)
                                .rotationEffect(.degrees(appear ? 0 : -45))
                            Text("Symbiotic")
                                .font(.system(size: compact ? 42 : 54, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: MenuColors.blue.opacity(0.8), radius: 25)
                                .offset(y: appear ? 0 : 20)
                                .opacity(appear ? 1 : 0)
                            if let name, hasCreature {
                                Text("\(name) is waiting for you")
                                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .opacity(appear ? 1 : 0)
                            }
                        }

                        VStack(spacing: compact ? 14 : 20) {
                            if hasCreature {
                                MenuButton(text: "Enter Habitat", color: MenuColors.green, action: onPlay)
                                    .offset(y: appear ? 0 : 40).opacity(appear ? 1 : 0)
                            }
                            MenuButton(text: hasCreature ? "Adopt New Creature" : "Adopt First Creature", color: MenuColors.pink, action: onAdopt)
                                .offset(y: appear ? 0 : 60).opacity(appear ? 1 : 0)
                            if hasCreature {
                                MenuButton(text: "Regenerate World", color: MenuColors.blue, action: onRegenerate)
                                    .offset(y: appear ? 0 : 80).opacity(appear ? 1 : 0)
                            }
                        }
                        Spacer(minLength: compact ? 12 : 24)
                        Button(action: onSettings) {
                            Label("Settings", systemImage: "gearshape.fill")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 18).padding(.vertical, 10)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .opacity(appear ? 1 : 0)
                        .padding(.bottom, 12)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) { appear = true }
        }
        .onDisappear { appear = false }
    }
}

enum MenuColors {
    static let green = Color(red: 0.62, green: 0.93, blue: 0.70)
    static let blue = Color(red: 0.60, green: 0.80, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.68, blue: 0.82)
    static let purple = Color(red: 0.78, green: 0.66, blue: 1.0)
}

struct MenuButton: View {
    let text: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            Text(text)
                .font(.title3.bold())
                .frame(width: 280, height: 62)
                .background(color.opacity(0.7))
                .background(.ultraThinMaterial)
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .shadow(color: color.opacity(0.5), radius: 15, y: 5)
                .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1.5))
        }
        .buttonStyle(MenuPress())
    }
}

private struct MenuPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Rotating pastel light on black, like looking into a portal.
struct PortalBackground: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                Color.black
                AngularGradient(colors: [MenuColors.green, MenuColors.blue, MenuColors.purple, MenuColors.pink, MenuColors.green],
                                center: .center, angle: .degrees(t * 12))
                    .blur(radius: 60)
                    .opacity(0.55)
                    .scaleEffect(1.4)
                AngularGradient(colors: [MenuColors.pink.opacity(0), MenuColors.blue, MenuColors.pink.opacity(0), MenuColors.green, MenuColors.pink.opacity(0)],
                                center: .center, angle: .degrees(-t * 20))
                    .blur(radius: 80)
                    .opacity(0.45)
                    .mask(Circle().scaleEffect(0.6 + 0.05 * sin(t * 0.8)).blur(radius: 40))
                RadialGradient(colors: [.clear, .black.opacity(0.7)], center: .center, startRadius: 120, endRadius: 520)
            }
        }
    }
}

// MARK: - Thought bubble

/// What he's thinking, floating above him: his needs, his musings, or a bit of today's news.
struct ThoughtBubble: View {
    let text: String

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 4) {
                Text(text)
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .italic()
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.5), lineWidth: 1))
                HStack(spacing: 0) {
                    Circle().fill(.ultraThinMaterial).frame(width: 12, height: 12)
                    Circle().fill(.ultraThinMaterial).frame(width: 7, height: 7).offset(x: 6, y: 10)
                }
            }
            .frame(maxWidth: min(290, geo.size.width - 48))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .offset(y: -min(90, max(54, geo.size.height * 0.12)))
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Thinking: \(text)")
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    let model: GameModel
    @AppStorage(NewsService.enabledKey) private var newsThoughts = true
    @AppStorage(NewsService.filterKey) private var filterBadNews = true
    @AppStorage(GameModel.clearViewKey) private var clearView = true
    @AppStorage(GameModel.caveHomeKey) private var caveHome = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Audio") {
                    Toggle("Cute sounds & music", isOn: Binding(
                        get: { !model.isMuted },
                        set: { model.setMuted(!$0) }
                    ))
                }
                Section {
                    Toggle("News in his thoughts", isOn: $newsThoughts)
                    Toggle("Filter distressing news", isOn: $filterBadNews)
                        .disabled(!newsThoughts)
                } header: {
                    Text("Thoughts")
                } footer: {
                    Text("Now and then he thinks about a headline from Google News. Filtering leaves out stories about violence, death and disasters.")
                }
                Section {
                    Toggle("Hide trees in front of him", isOn: $clearView)
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Trees, bushes and rocks between the camera and him aren't drawn, so he never disappears behind them. Zoom out past halfway and they come back.")
                }
                Section("Home") {
                    Picker("He lives in", selection: $caveHome) {
                        Text("Nest").tag(false)
                        Text("Cave").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Display") {
                    Toggle("Show frame rate", isOn: Binding(get: { model.showFPS }, set: { model.showFPS = $0 }))
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: newsThoughts) { _, _ in model.newsSettingsChanged() }
        .onChange(of: filterBadNews) { _, _ in model.newsSettingsChanged() }
        .onChange(of: clearView) { _, _ in model.clearViewChanged() }
        .onChange(of: caveHome) { _, _ in model.homeChanged() }
    }
}
