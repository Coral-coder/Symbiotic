import SwiftUI
import SwiftData

enum AppState {
    case menu
    case adopting
    case loading
    case playing
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Creature.birthday, order: .reverse) private var creatures: [Creature]
    
    @StateObject private var realityManager = RealitySceneManager()
    @StateObject private var speechManager = SpeechManager()
    @AppStorage("activeCreatureID") private var activeCreatureIDString: String = ""
    @State private var isHudExpanded = false
    @State private var appState: AppState = .menu
    @Environment(\.scenePhase) private var scenePhase
    
    @State private var isChatting: Bool = false
    @State private var chatInput: String = ""
    @State private var chatMessages: [ChatMessage] = []
    
    @State private var isShowingSettings = false
    
    let uiTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    private var activeCreature: Creature? {
        if let id = UUID(uuidString: activeCreatureIDString) {
            return creatures.first(where: { $0.id == id }) ?? creatures.first
        }
        return creatures.first
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                if appState == .menu || appState == .loading {
                    PortalBackgroundView()
                        .transition(.opacity)
                }
                
                switch appState {
                case .menu:
                    MainMenuView(
                        creatures: creatures,
                        onPlay: {
                            appState = .loading
                            realityManager.rebuildWorld()
                        },
                        onAdopt: {
                            appState = .adopting
                        },
                        onRegenerate: {
                            if let creature = creatures.first {
                                creature.worldSeed = Int.random(in: 1...99999999)
                            }
                            appState = .loading
                            realityManager.rebuildWorld()
                        }
                    )
                    
                case .adopting:
                    AdoptionView(
                        onAdopt: { name, h1, h2, h3, interests in
                            let shape = ShapeType.allCases.randomElement()!
                            let pattern = PatternType.allCases.randomElement()!
                            let newCreature = Creature(name: name, hue: h1, hue2: h2, hue3: h3, pattern: pattern, shape: shape, interests: interests)
                            modelContext.insert(newCreature)
                            
                            // Select the new creature
                            activeCreatureIDString = newCreature.id.uuidString
                            
                            appState = .loading
                            realityManager.creatureModel = newCreature
                            realityManager.rebuildWorld()
                            
                            // FORCE SAVE IMMEDIATELY
                            do {
                                try modelContext.save()
                                print("✅ Adopted \(name) and saved to disk.")
                            } catch {
                                print("❌ Failed to save new creature: \(error)")
                            }
                        },
                        onCancel: {
                            appState = .menu
                        }
                    )
                    
                case .loading:
                    LoadingPortalView()
                        .onChange(of: realityManager.isLoaded) { _, isLoaded in
                            if isLoaded {
                                withAnimation {
                                    appState = .playing
                                }
                            }
                        }
                    
                case .playing:
                    playingView
                }
            }
        }
        .tint(.black)
        .onAppear {
            NotificationService.shared.requestPermissions()
        }
        .onReceive(uiTimer) { _ in }
        .onChange(of: scenePhase) { _, oldPhase in
            guard let creature = activeCreature, appState == .playing else { return }
            
            if scenePhase == .background {
                creature.hunger = realityManager.currentNeeds.hunger
                creature.energy = realityManager.currentNeeds.energy
                creature.happiness = realityManager.currentNeeds.happiness
                creature.lastUpdated = .now
                try? modelContext.save()
                NotificationService.shared.scheduleReminders(for: creature)
            } else if scenePhase == .active {
                creature.applyBackgroundDecay()
                realityManager.currentNeeds = (creature.hunger, creature.energy, creature.happiness)
                NotificationService.shared.cancelAllNotifications()
            }
        }
        .onChange(of: speechManager.isListening) { _, isListening in
            if !isListening && !speechManager.transcript.isEmpty {
                handleSpeechInput(speechManager.transcript)
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(creatureName: activeCreature?.name ?? "your creature")
        }
    }
    
    private func handleSpeechInput(_ text: String) {
        guard let creature = activeCreature else { return }
        // 1. Add user message
        chatMessages.append(ChatMessage(text: text, isUser: true))
        
        // 2. Generate "intelligent" response text
        let response = generateIntelligentResponse(to: text, creature: creature)
        
        // 3. Pass to RealityManager for visual speech bubble and actions
        realityManager.processSpeech(text: text, response: response)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            withAnimation {
                chatMessages.append(ChatMessage(text: response, isUser: false))
            }
        }
    }
    
    @ViewBuilder
    var playingView: some View {
        if let creature = activeCreature {
            RealityHabitatView(manager: realityManager)
                .ignoresSafeArea()
                .onAppear {
                    if realityManager.creatureEntity == nil {
                        realityManager.creatureModel = creature
                        realityManager.addCreature(creature)
                    }
                    realityManager.currentNeeds = (creature.hunger, creature.energy, creature.happiness)
                }
            
            VStack {
                HStack {
                    Button(action: {
                        withAnimation { appState = .menu }
                    }) {
                        Image(systemName: "house.fill")
                            .foregroundStyle(.black.opacity(0.7))
                            .padding(12)
                            .background(.white.opacity(0.8))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.1), radius: 5)
                    }
                    .padding(.leading)
                    
                    Button(action: {
                        withAnimation(.spring) {
                            realityManager.cameraMode = (realityManager.cameraMode == .follow) ? .freeform : .follow
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: realityManager.cameraMode == .follow ? "video.fill" : "video.slash.fill")
                            Text(realityManager.cameraMode == .follow ? "Camera: Follow" : "Camera: Free")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                        }
                        .foregroundStyle(.black.opacity(0.7))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.8))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.1), radius: 5)
                    }
                    .padding(.leading, 8)
                    
                    Button(action: {
                        PiPManager.shared.togglePiP()
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }) {
                        Image(systemName: "pip.fill")
                            .foregroundStyle(.black.opacity(0.7))
                            .padding(8)
                            .background(.white.opacity(0.8))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.1), radius: 5)
                    }
                    .padding(.leading, 8)
                    
                    Spacer()
                    
                    HStack(spacing: 12) {
                        GameValuePlate(icon: "star.fill", value: "\(creature.points)", color: .orange)
                        GameValuePlate(icon: "hourglass", value: formatTime(creature.timeAlive), color: .purple)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        isShowingSettings = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }) {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(.black.opacity(0.7))
                            .padding(8)
                            .background(.white.opacity(0.8))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.1), radius: 5)
                    }
                    .padding(.trailing)
                }
                
                Spacer()
                
                ZStack(alignment: .bottomTrailing) {
                    if isHudExpanded {
                        VStack(spacing: 20) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(creature.name)
                                        .font(.system(.title, design: .rounded, weight: .bold))
                                    Text("“\(creature.currentThought ?? " Thinking...")”")
                                        .font(.system(.caption, design: .rounded, weight: .medium))
                                        .italic()
                                        .foregroundStyle(.black.opacity(0.6))
                                }
                                Spacer()
                                Button {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                        isHudExpanded = false
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(.black.opacity(0.3))
                                }
                            }
                            
                            VStack(spacing: 12) {
                                StatBar(label: "Hunger", value: realityManager.currentNeeds.hunger, color: AppColors.pastelPink)
                                StatBar(label: "Energy", value: realityManager.currentNeeds.energy, color: AppColors.pastelBlue)
                                StatBar(label: "Mood", value: realityManager.currentNeeds.happiness, color: AppColors.pastelGreen)
                            }
                            
                            HStack(spacing: 24) {
                                ActionButton(icon: "fork.knife", color: AppColors.pastelPink) {
                                    withAnimation { creature.feed() }
                                    realityManager.spawnFoodPellet()
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                                ActionButton(icon: "tennisball.fill", color: AppColors.pastelBlue) {
                                    creature.play()
                                    realityManager.spawnBeachBall(overHead: true)
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                                ActionButton(icon: "moon.fill", color: AppColors.pastelBlue) {
                                    withAnimation { creature.rest() }
                                    realityManager.commandSleep()
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                                ActionButton(icon: speechManager.isListening ? "mic.fill" : "mic", color: speechManager.isListening ? .red : .purple) {
                                    if speechManager.isListening {
                                        speechManager.stopListening()
                                        if !speechManager.transcript.isEmpty {
                                            handleSpeechInput(speechManager.transcript)
                                        }
                                    } else {
                                        speechManager.startListening()
                                    }
                                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                }
                                .overlay {
                                    if speechManager.isListening {
                                        Circle().stroke(.red.opacity(0.5), lineWidth: 4).scaleEffect(1.2).opacity(0.5)
                                            .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: speechManager.isListening)
                                    }
                                }
                                ActionButton(icon: "message.fill", color: AppColors.pastelPink) {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                        isChatting = true
                                    }
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                            }
                            .padding(.top, 8)
                        }
                        .padding(24)
                        .background(ZStack { Color.white.opacity(0.4); Color.white.opacity(0.1).background(.ultraThinMaterial) })
                        .clipShape(RoundedRectangle(cornerRadius: 35))
                        .overlay(RoundedRectangle(cornerRadius: 35).stroke(.white.opacity(0.5), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.08), radius: 20, x: 0, y: 10)
                        .padding(20)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .bottom).combined(with: .opacity)))
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { isHudExpanded = true }
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        } label: {
                            Image(systemName: "hand.tap.fill")
                                .font(.title2).foregroundStyle(.white).padding(18)
                                .background(.black.opacity(0.3)).background(.ultraThinMaterial)
                                .clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
                                .shadow(color: .black.opacity(0.2), radius: 10)
                        }
                        .padding(30)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            
            if isChatting, let creature = activeCreature {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation { isChatting = false }
                    }
                
                ChatOverlayView(isChatting: $isChatting, chatInput: $chatInput, chatMessages: $chatMessages, creatureName: creature.name) { text in
                    handleSpeechInput(text)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            
            if speechManager.isListening && !speechManager.transcript.isEmpty {
                VStack {
                    Text(speechManager.transcript)
                        .font(.system(.headline, design: .rounded))
                        .padding()
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                        .shadow(radius: 5)
                        .padding(.top, 100)
                    Spacer()
                }
            }
        } else {
            // Fallback if activeCreature is magically nil
            EmptyHomeView {
                // Not used anymore due to AppState routing, but keeps compiler happy
            }
        }
    }
}

// MARK: - SETTINGS VIEW
struct SettingsView: View {
    let creatureName: String
    @Environment(\.dismiss) var dismiss
    @AppStorage("filterBadNews") private var filterBadNews: Bool = true
    
    @AppStorage("enableUSDZTrees") private var enableUSDZTrees: Bool = false
    @AppStorage("enableUSDZGrass") private var enableUSDZGrass: Bool = false
    @AppStorage("enableUSDZFlowers") private var enableUSDZFlowers: Bool = false
    @AppStorage("enableUSDZFish") private var enableUSDZFish: Bool = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Content Settings"), footer: Text("When enabled, \(creatureName) will automatically filter out and avoid reading news articles containing violent or distressing keywords.")) {
                    Toggle("Filter Distressing News", isOn: $filterBadNews)
                        .tint(AppColors.pastelBlue)
                }
                
                Section(header: Text("Habitat Debug (USDZ Assets)"), footer: Text("Enable these 3D assets one at a time to determine which one causes the memory crash. You must re-enter the habitat for changes to apply.")) {
                    Toggle("Enable USDZ Trees", isOn: $enableUSDZTrees)
                    Toggle("Enable USDZ Grass", isOn: $enableUSDZGrass)
                    Toggle("Enable USDZ Flowers", isOn: $enableUSDZFlowers)
                    Toggle("Enable USDZ Fish", isOn: $enableUSDZFish)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - MAIN MENU VIEW
struct MainMenuView: View {
    let creatures: [Creature]
    let onPlay: () -> Void
    let onAdopt: () -> Void
    let onRegenerate: () -> Void
    
    var body: some View {
        VStack(spacing: 50) {
            VStack(spacing: 10) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 70))
                    .foregroundStyle(AppColors.pastelGreen)
                    .shadow(color: AppColors.pastelGreen.opacity(0.8), radius: 20)
                Text("Symbiotic")
                    .font(.system(size: 60, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: AppColors.pastelBlue.opacity(0.8), radius: 25)
            }
            
            VStack(spacing: 24) {
                if !creatures.isEmpty {
                    Button(action: onPlay) {
                        Text("Enter Habitat")
                            .font(.title2.bold())
                            .frame(width: 280, height: 70)
                            .background(AppColors.pastelGreen.opacity(0.7))
                            .background(.ultraThinMaterial)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .shadow(color: AppColors.pastelGreen.opacity(0.5), radius: 15, y: 5)
                            .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1.5))
                    }
                    
                    Button(action: onRegenerate) {
                        Text("Regenerate World")
                            .font(.title3.bold())
                            .frame(width: 280, height: 70)
                            .background(AppColors.pastelBlue.opacity(0.7))
                            .background(.ultraThinMaterial)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .shadow(color: AppColors.pastelBlue.opacity(0.5), radius: 15, y: 5)
                            .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1.5))
                    }
                }
                
                Button(action: onAdopt) {
                    Text(creatures.isEmpty ? "Adopt First Creature" : "Adopt New Creature")
                        .font(.title3.bold())
                        .frame(width: 280, height: 70)
                        .background(AppColors.pastelPink.opacity(0.7))
                        .background(.ultraThinMaterial)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .shadow(color: AppColors.pastelPink.opacity(0.5), radius: 15, y: 5)
                        .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1.5))
                }
            }
        }
    }
}

// MARK: - ADOPTION VIEW
struct AdoptionView: View {
    let onAdopt: (String, Double, Double?, Double?, [String]) -> Void
    let onCancel: () -> Void
    
    @State private var name: String = ""
    @State private var hue1: Double = 200
    @State private var useHue2: Bool = false
    @State private var hue2: Double = 280
    @State private var useHue3: Bool = false
    @State private var hue3: Double = 60
    
    @State private var interests: Set<String> = []
    let availableInterests = ["Tech", "Space", "Nature", "Art", "Sports", "Music", "Food", "Science"]
    
    var body: some View {
        Form {
            Section("Creature Details") {
                TextField("Name your creature", text: $name)
            }
            
            Section("Color Palette (Creates a Gradient)") {
                VStack(spacing: 15) {
                    ColorPickerRow(label: "Base Color", hue: $hue1)
                    
                    Toggle("Add Secondary Color", isOn: $useHue2)
                    if useHue2 {
                        ColorPickerRow(label: "Color 2", hue: $hue2)
                    }
                    
                    Toggle("Add Tertiary Color", isOn: $useHue3)
                    if useHue3 {
                        ColorPickerRow(label: "Color 3", hue: $hue3)
                    }
                }
                .padding(.vertical, 8)
            }
            
            Section("Interests (For Tailored Thoughts & News)") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(availableInterests, id: \.self) { interest in
                            Button(action: {
                                if interests.contains(interest) { interests.remove(interest) }
                                else { interests.insert(interest) }
                            }) {
                                Text(interest)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(interests.contains(interest) ? AppColors.pastelBlue : Color.gray.opacity(0.2))
                                    .foregroundColor(interests.contains(interest) ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.vertical, 4)
            }
            
            Section {
                Button {
                    let finalHue2 = useHue2 ? hue2 : nil
                    let finalHue3 = useHue3 ? hue3 : nil
                    onAdopt(name, hue1, finalHue2, finalHue3, Array(interests))
                } label: {
                    Text("Adopt!")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .foregroundColor(name.isEmpty ? .gray : AppColors.pastelBlue)
                }
                .disabled(name.isEmpty)
                
                Button(action: onCancel) {
                    Text("Cancel")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .foregroundColor(.red)
                }
            }
        }
        .navigationTitle("Adoption Center")
    }
}

struct ColorPickerRow: View {
    let label: String
    @Binding var hue: Double
    
    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            Circle()
                .fill(Color(hue: hue/360.0, saturation: 0.6, brightness: 0.9))
                .frame(width: 24, height: 24)
            Slider(value: $hue, in: 0...360)
                .frame(width: 150)
        }
    }
}

// Existing Supporting Views below...
struct GameValuePlate: View {
    let icon: String
    let value: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(value)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.white.opacity(0.8))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.05), radius: 3)
    }
}

struct StatBar: View {
    let label: String
    let value: Double
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(.subheadline, design: .rounded, weight: .bold))
                Spacer()
                Text("\(Int(value * 100))%").font(.caption.monospacedDigit())
            }
            .foregroundStyle(.black.opacity(0.6))
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.2))
                    RoundedRectangle(cornerRadius: 10).fill(color)
                        .frame(width: geo.size.width * CGFloat(value))
                }
            }
            .frame(height: 8)
        }
    }
}

struct ActionButton: View {
    let icon: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.black.opacity(0.7))
                .frame(width: 55, height: 55)
                .background(color.opacity(0.4))
                .clipShape(Circle())
                .overlay(Circle().stroke(color.opacity(0.6), lineWidth: 1.5))
        }
    }
}

struct EmptyHomeView: View {
    let action: () -> Void
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 80))
                .foregroundStyle(AppColors.pastelPink)
            Text("No creatures yet!")
                .font(.title2.bold())
            Button("Adopt your first friend", action: action)
                .buttonStyle(.borderedProminent)
                .tint(AppColors.pastelBlue)
        }
    }
}

func formatTime(_ interval: TimeInterval) -> String {
    let hours = Int(interval) / 3600
    let minutes = Int(interval) / 60 % 60
    return String(format: "%02d:%02d", hours, minutes)
}

// MARK: - CHAT INTELLIGENCE
struct ChatMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
}

struct ChatOverlayView: View {
    @Binding var isChatting: Bool
    @Binding var chatInput: String
    @Binding var chatMessages: [ChatMessage]
    let creatureName: String
    let onSend: (String) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Chat with \(creatureName)")
                    .font(.headline.bold())
                Spacer()
                Button {
                    withAnimation { isChatting = false }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.gray)
                        .font(.title2)
                }
            }
            .padding()
            .background(.white.opacity(0.95))
            
            Divider()
            
            // Messages Scroll
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if chatMessages.isEmpty {
                            Text("\(creatureName) is waiting for you to say hi! 👋")
                                .font(.callout)
                                .foregroundStyle(.gray)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.top, 40)
                        }
                        
                        ForEach(chatMessages) { message in
                            HStack {
                                if message.isUser { Spacer() }
                                
                                Text(message.text)
                                    .padding(12)
                                    .background(message.isUser ? AppColors.pastelBlue : Color.gray.opacity(0.2))
                                    .foregroundStyle(message.isUser ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                
                                if !message.isUser { Spacer() }
                            }
                            .padding(.horizontal)
                            .id(message.id)
                        }
                    }
                    .padding(.vertical)
                }
                .onChange(of: chatMessages.count) { _ in
                    if let lastId = chatMessages.last?.id {
                        withAnimation { proxy.scrollTo(lastId, anchor: .bottom) }
                    }
                }
            }
            .background(.white.opacity(0.85))
            
            Divider()
            
            // Input Field
            HStack {
                TextField("Message \(creatureName)...", text: $chatInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { sendMessage() }
                
                Button(action: sendMessage) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .foregroundStyle(chatInput.isEmpty ? .gray : AppColors.pastelBlue)
                }
                .disabled(chatInput.isEmpty)
            }
            .padding()
            .background(.white.opacity(0.95))
        }
        .frame(height: 500)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.15), radius: 20)
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
    }
    
    private func sendMessage() {
        guard !chatInput.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let text = chatInput
        chatInput = ""
        onSend(text)
    }
}

func generateIntelligentResponse(to input: String, creature: Creature) -> String {
    let lowerInput = input.lowercased()
    
    if lowerInput.contains("hello") || lowerInput.contains("hi") {
        return "Hi there! I missed you! What are we doing today?"
    } else if lowerInput.contains("how are you") || lowerInput.contains("how do you feel") {
        if creature.happiness > 0.7 {
            return "I feel amazing! The world is so bright today!"
        } else if creature.energy < 0.4 {
            return "I'm a little sleepy... 🥱"
        } else if creature.hunger < 0.4 {
            return "My tummy is rumbling. Do you have any food?"
        } else {
            return "I'm doing okay! Just waddling around my habitat."
        }
    } else if lowerInput.contains("love you") {
        return "I love you too! We are best friends! 🥰"
    } else if lowerInput.contains("what") && (lowerInput.contains("doing") || lowerInput.contains("up")) {
        return "Just exploring my world! Did you know my habitat is fully procedurally generated? It's huge!"
    } else if lowerInput.contains("food") || lowerInput.contains("eat") || lowerInput.contains("hungry") {
        return "Oooh! Are you going to spawn a food pellet for me? I love those!"
    } else if lowerInput.contains("play") || lowerInput.contains("ball") {
        return "Yes! Throw the ball! I want to kick it!"
    } else if lowerInput.contains("name") {
        return "My name is \(creature.name), but you already knew that! 😉"
    } else if lowerInput.contains("weather") {
        return "I like watching the sky change. It makes me think about big things."
    } else if lowerInput.contains("why") {
        return "That's a very philosophical question. I'm just a little AR creature, so I don't have all the answers. But I like wondering!"
    } else if lowerInput.contains("joke") {
        let jokes = [
            "Why did the AR creature cross the plane? To get to the other anchor!",
            "What do you call a fake noodle? An impasta! Wait, I'm a gel blob, not a noodle.",
            "I'd tell you a joke about UDP, but you might not get it."
        ]
        return jokes.randomElement()!
    } else {
        // Dynamic contextual fallback
        let words = input.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count > 3 }
            
        if let word = words.randomElement() {
            return "Hmm... '\(word)'... That sounds interesting! Tell me more?"
        } else {
            let fallbacks = [
                "That's so interesting! Tell me more.",
                "Wow, I never thought of it that way.",
                "Hmm... *waddles thoughtfully* ... I agree!",
                "Are you sure? Being a digital creature, things look a bit different to me.",
                "Haha! You always say the funniest things."
            ]
            return fallbacks.randomElement()!
        }
    }
}

// MARK: - AESTHETIC VIEWS
struct PortalBackgroundView: View {
    @State private var rotation1: Double = 0
    @State private var rotation2: Double = 360
    @State private var pulse: CGFloat = 1.0
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            AngularGradient(colors: [AppColors.pastelBlue, AppColors.pastelPink, AppColors.pastelGreen, AppColors.pastelBlue], center: .center, angle: .degrees(rotation1))
                .blur(radius: 60)
                .opacity(0.8)
                .rotationEffect(.degrees(rotation1))
                .scaleEffect(pulse)
            
            AngularGradient(colors: [AppColors.pastelPink, AppColors.pastelGreen, AppColors.pastelPink], center: .center, angle: .degrees(rotation2))
                .blur(radius: 80)
                .opacity(0.5)
                .blendMode(.screen)
                .rotationEffect(.degrees(rotation2))
                .scaleEffect(2.0 - pulse)
                
            RadialGradient(colors: [.clear, .black.opacity(0.8)], center: .center, startRadius: 100, endRadius: 400)
                .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.linear(duration: 20).repeatForever(autoreverses: false)) {
                rotation1 = 360
            }
            withAnimation(.linear(duration: 25).repeatForever(autoreverses: false)) {
                rotation2 = 0
            }
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) {
                pulse = 1.2
            }
        }
    }
}

struct LoadingPortalView: View {
    @State private var spin = false
    
    var body: some View {
        VStack(spacing: 40) {
            ZStack {
                Circle()
                    .stroke(AppColors.pastelBlue.opacity(0.3), lineWidth: 8)
                    .frame(width: 120, height: 120)
                
                Circle()
                    .trim(from: 0, to: 0.6)
                    .stroke(
                        LinearGradient(colors: [AppColors.pastelPink, AppColors.pastelGreen], startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .frame(width: 120, height: 120)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 1.5).repeatForever(autoreverses: false), value: spin)
                
                Image(systemName: "sparkles")
                    .font(.largeTitle)
                    .foregroundStyle(.white)
                    .shadow(color: AppColors.pastelPink, radius: 10)
            }
            
            Text("Opening Gateway to Habitat...")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .shadow(radius: 5)
        }
        .onAppear {
            spin = true
        }
    }
}
