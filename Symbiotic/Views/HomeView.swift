import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var creatures: [Creature]
    
    @StateObject private var realityManager = RealitySceneManager()
    @StateObject private var speechManager = SpeechManager()
    @State private var activeCreatureIndex = 0
    @State private var isHudExpanded = false
    @Environment(\.scenePhase) private var scenePhase
    
    // Timer for real-time age/points UI updates
    let uiTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    private var activeCreature: Creature? {
        guard !creatures.isEmpty else { return nil }
        return creatures[min(activeCreatureIndex, creatures.count - 1)]
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                if let creature = activeCreature {
                    // High-Fidelity RealityKit Habitat
                    RealityHabitatView(manager: realityManager)
                        .ignoresSafeArea()
                        .onAppear {
                            realityManager.addCreature(creature)
                            realityManager.currentNeeds = (creature.hunger, creature.energy, creature.happiness)
                        }
                        .onChange(of: [Float(creature.hue), Float(creature.hunger), Float(creature.energy), Float(creature.happiness)] as [Float]) { _, _ in
                            // Sync changes to simulation
                            realityManager.currentNeeds = (creature.hunger, creature.energy, creature.happiness)
                        }
                    
                    VStack {
                        VStack(spacing: 8) {
                            HStack {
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
                                .padding(.leading)
                                
                                Spacer()
                                
                                // GAME STATS HEADER
                                HStack(spacing: 12) {
                                    GameValuePlate(icon: "star.fill", value: "\(creature.points)", color: .orange)
                                    GameValuePlate(icon: "hourglass", value: formatTime(creature.timeAlive), color: .purple)
                                }
                                
                                Spacer()
                                
                                NavigationLink(destination: CollectionView()) {
                                    Image(systemName: "square.grid.2x2.fill")
                                        .foregroundStyle(.black.opacity(0.6))
                                        .padding(10)
                                        .background(.white.opacity(0.8))
                                        .clipShape(Circle())
                                        .shadow(color: .black.opacity(0.1), radius: 5)
                                }
                                .padding()
                            }
                        }
                        
                        Spacer()
                        
                        ZStack(alignment: .bottomTrailing) {
                            if isHudExpanded {
                                // Stat Card (Floating at the bottom)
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
                                        
                                        // Specific Close Button for the Card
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
                                        
                                        // NEW: Microphone Button
                                        ActionButton(icon: speechManager.isListening ? "mic.fill" : "mic", color: speechManager.isListening ? .red : .purple) {
                                            if speechManager.isListening {
                                                speechManager.stopListening()
                                                // Trigger response when manual stop
                                                if !speechManager.transcript.isEmpty {
                                                    realityManager.processSpeech(speechManager.transcript)
                                                }
                                            } else {
                                                speechManager.startListening()
                                            }
                                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                        }
                                        .overlay {
                                            if speechManager.isListening {
                                                Circle()
                                                    .stroke(.red.opacity(0.5), lineWidth: 4)
                                                    .scaleEffect(1.2)
                                                    .opacity(0.5)
                                                    .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: speechManager.isListening)
                                            }
                                        }
                                    }
                                    .padding(.top, 8)
                                }
                                .padding(24)
                                .background(
                                    ZStack {
                                        Color.white.opacity(0.4)
                                        Color.white.opacity(0.1).background(.ultraThinMaterial)
                                    }
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 35))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 35)
                                        .stroke(.white.opacity(0.5), lineWidth: 1.5)
                                )
                                .shadow(color: .black.opacity(0.08), radius: 20, x: 0, y: 10)
                                .padding(20)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .bottom).combined(with: .opacity)
                                ))
                            } else {
                                // Minimalist Toggle Button (Visible when collapsed)
                                Button {
                                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                                        isHudExpanded = true
                                    }
                                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                                } label: {
                                    Image(systemName: "hand.tap.fill")
                                        .font(.title2)
                                        .foregroundStyle(.white)
                                        .padding(18)
                                        .background(.black.opacity(0.3))
                                        .background(.ultraThinMaterial)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
                                        .shadow(color: .black.opacity(0.2), radius: 10)
                                }
                                .padding(30)
                                .transition(.scale.combined(with: .opacity))
                            }
                        }
                    }
                    
                    // TRANSCRIPT OVERLAY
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
                    EmptyHomeView {
                        let new = Creature.random(name: "Bubbles")
                        modelContext.insert(new)
                    }
                }
            }
        }
        .tint(.black)
        .onAppear {
            NotificationService.shared.requestPermissions()
        }
        .onReceive(uiTimer) { _ in
            // Force redraw of game stats every second
        }
        .onChange(of: scenePhase) { _, oldPhase in
            guard let creature = activeCreature else { return }
            
            if scenePhase == .background {
                // SAVE & SCHEDULE
                creature.hunger = realityManager.currentNeeds.hunger
                creature.energy = realityManager.currentNeeds.energy
                creature.happiness = realityManager.currentNeeds.happiness
                creature.lastUpdated = .now
                
                NotificationService.shared.scheduleReminders(for: creature)
            } else if scenePhase == .active {
                // LOAD & SIMULATE
                creature.applyBackgroundDecay()
                realityManager.currentNeeds = (creature.hunger, creature.energy, creature.happiness)
                
                NotificationService.shared.cancelAllNotifications()
            }
        }
        .onChange(of: speechManager.isListening) { _, isListening in
            // Auto-trigger speech processing when listening naturally stops (timer or silence)
            if !isListening && !speechManager.transcript.isEmpty {
                realityManager.processSpeech(speechManager.transcript)
            }
        }
    }
    
    private func formatTime(_ interval: TimeInterval) -> String {
        let hours = Int(interval) / 3600
        let minutes = Int(interval) / 60 % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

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
