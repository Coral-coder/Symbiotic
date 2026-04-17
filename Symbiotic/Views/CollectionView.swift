import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var creatures: [Creature]
    
    @State private var showingBreeding = false
    
    let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]
    
    var body: some View {
        ZStack {
            AppColors.rainbowGradient.opacity(0.1).ignoresSafeArea()
            
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(creatures) { creature in
                        NavigationLink(destination: CreatureDetailView(creature: creature)) {
                            VStack {
                                CreatureView(creature: creature, size: 80)
                                Text(creature.name)
                                    .font(.system(.headline, design: .rounded))
                                    .foregroundStyle(.black.opacity(0.7))
                                Text("Gen 1") // Placeholder
                                    .font(.caption)
                                    .foregroundStyle(.black.opacity(0.4))
                            }
                            .padding(12)
                            .background(.white.opacity(0.8))
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                            .shadow(color: .black.opacity(0.05), radius: 10)
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Your Collection")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: { showingBreeding = true }) {
                    HStack {
                        Image(systemName: "heart.fill")
                        Text("Breed")
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(AppColors.pastelPink)
                    .clipShape(Capsule())
                }
            }
        }
        .sheet(isPresented: $showingBreeding) {
            BreedingView()
        }
    }
}

// Minimal Detail View
struct CreatureDetailView: View {
    let creature: Creature
    var body: some View {
        VStack {
            CreatureView(creature: creature, size: 250)
            Text(creature.name).font(.system(.largeTitle, design: .rounded, weight: .bold))
            // Stats etc
        }
    }
}
