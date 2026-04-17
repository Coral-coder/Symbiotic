import SwiftUI
import SwiftData

struct BreedingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var creatures: [Creature]
    
    @State private var parent1: Creature?
    @State private var parent2: Creature?
    @State private var isBreeding = false
    @State private var showedResult = false
    @State private var baby: Creature?
    
    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.rainbowGradient.opacity(0.1).ignoresSafeArea()
                
                VStack(spacing: 40) {
                    Text("Select two parents")
                        .font(.system(.title2, design: .rounded).bold())
                    
                    HStack(spacing: 30) {
                        ParentSlot(creature: parent1, label: "Parent 1") {
                            // Selection logic
                        }
                        Image(systemName: "plus").font(.title.bold()).foregroundStyle(.gray)
                        ParentSlot(creature: parent2, label: "Parent 2") {
                            // Selection logic
                        }
                    }
                    
                    if isBreeding {
                        VStack {
                            ProgressView()
                                .tint(AppColors.pastelPink)
                                .scaleEffect(2)
                            Text("Mixing Genes...").padding(.top)
                        }
                    }
                    
                    Spacer()
                    
                    Button("BREED") {
                        startBreeding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppColors.pastelPink)
                    .disabled(parent1 == nil || parent2 == nil || isBreeding)
                    .padding()
                }
                .padding()
            }
            .navigationTitle("Breeding Center")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            // Simple selection sheet
            .overlay {
                if let selectionSlot = slotToSelect {
                    SelectionOverlay(creatures: creatures, exclude: selectionSlot == 1 ? parent2 : parent1) { selected in
                        if selectionSlot == 1 { parent1 = selected }
                        else { parent2 = selected }
                        slotToSelect = nil
                    }
                }
            }
            .alert("A New Life!", isPresented: $showedResult) {
                Button("Welcome Home") { dismiss() }
            } message: {
                if let baby = baby {
                    Text("Meet \(baby.name), a perfect blend of its parents!")
                }
            }
        }
    }
    
    @State private var slotToSelect: Int?
    
    func startBreeding() {
        guard let p1 = parent1, let p2 = parent2 else { return }
        isBreeding = true
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            let newBaby = Creature.breed(p1: p1, p2: p2, name: "Baby \(creatures.count)")
            modelContext.insert(newBaby)
            self.baby = newBaby
            isBreeding = false
            showedResult = true
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
    }
}

struct ParentSlot: View {
    let creature: Creature?
    let label: String
    let action: () -> Void
    
    var body: some View {
        VStack {
            if let creature = creature {
                CreatureView(creature: creature, size: 70)
                Text(creature.name).font(.system(.caption, design: .rounded).bold())
            } else {
                VStack {
                    Image(systemName: "heart.badge.plus")
                        .font(.largeTitle)
                    Text(label).font(.caption)
                }
                .frame(width: 80, height: 100)
                .background(.white.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 20))
            }
        }
        .onTapGesture(perform: action)
    }
}

struct SelectionOverlay: View {
    let creatures: [Creature]
    let exclude: Creature?
    let onSelect: (Creature) -> Void
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack {
                Text("Select Parent").font(.headline).padding()
                ScrollView {
                    VStack {
                        ForEach(creatures) { c in
                            if c.id != exclude?.id {
                                Button(action: { onSelect(c) }) {
                                    HStack {
                                        CreatureView(creature: c, size: 40)
                                        Text(c.name).bold()
                                        Spacer()
                                    }
                                    .padding()
                                    .background(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 30))
            .padding(40)
        }
    }
}
