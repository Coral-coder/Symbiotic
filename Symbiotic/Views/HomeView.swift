import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var creatures: [Creature]
    
    @StateObject private var realityManager = RealitySceneManager()
    @State private var activeCreatureIndex = 0
    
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
                            realityManager.addCreature(color: UIColor(creature.color))
                        }
                        .onChange(of: creature.color) { _, newColor in
                            realityManager.addCreature(color: UIColor(newColor))
                        }
                    
                    VStack {
                        HStack {
                            Spacer()
                            NavigationLink(destination: CollectionView()) {
                                Image(systemName: "square.grid.2x2.fill")
                                    .foregroundStyle(.black.opacity(0.6))
                                    .padding(10)
                                    .background(.white.opacity(0.8))
                                    .clipShape(Circle())
                            }
                            .padding()
                        }
                        
                        Spacer()
                        
                        // Stat Card (Floating at the bottom)
                        VStack(spacing: 20) {
                            HStack {
                                Text(creature.name)
                                    .font(.system(.title, design: .rounded, weight: .bold))
                                Spacer()
                            }
                            
                            VStack(spacing: 12) {
                                StatBar(label: "Hunger", value: creature.hunger, color: AppColors.pastelPink)
                                StatBar(label: "Energy", value: creature.energy, color: AppColors.pastelBlue)
                                StatBar(label: "Mood", value: creature.happiness, color: AppColors.pastelGreen)
                            }
                            
                            HStack(spacing: 24) {
                                ActionButton(icon: "fork.knife", color: AppColors.pastelPink) {
                                    withAnimation { creature.feed() }
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                                ActionButton(icon: "play.fill", color: AppColors.pastelGreen) {
                                    withAnimation { creature.play() }
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                }
                                ActionButton(icon: "moon.fill", color: AppColors.pastelBlue) {
                                    withAnimation { creature.rest() }
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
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
                        .offset(y: 10)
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
            Image(systemName: "egg.fill")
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
