import SwiftUI

struct UnifiedBodyShape: Shape {
    var lfOffset: CGFloat // Left Front
    var rfOffset: CGFloat // Right Front
    var lbOffset: CGFloat // Left Back
    var rbOffset: CGFloat // Right Back
    
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(AnimatablePair(lfOffset, rfOffset), AnimatablePair(lbOffset, rbOffset))
        }
        set {
            lfOffset = newValue.first.first
            rfOffset = newValue.first.second
            lbOffset = newValue.second.first
            rbOffset = newValue.second.second
        }
    }
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        
        // Start top center
        path.move(to: CGPoint(x: w * 0.5, y: h * 0.1))
        
        // RF Limb (Top Right)
        path.addCurve(to: CGPoint(x: w * 0.9 + (rfOffset * 10), y: h * 0.4),
                      control1: CGPoint(x: w * 0.8, y: h * 0.1),
                      control2: CGPoint(x: w * 1.0, y: h * 0.2))
        
        // RB Limb (Bottom Right)
        path.addCurve(to: CGPoint(x: w * 0.8 + (rbOffset * 15), y: h * 0.85),
                      control1: CGPoint(x: w * 0.8, y: h * 0.6),
                      control2: CGPoint(x: w * 1.0, y: h * 0.75))
        
        // Base / LB Limb (Bottom Left)
        path.addCurve(to: CGPoint(x: w * 0.2 - (lbOffset * 15), y: h * 0.85),
                      control1: CGPoint(x: w * 0.5, y: h * 0.95),
                      control2: CGPoint(x: w * 0.4, y: h * 0.95))
        
        // LF Limb (Top Left)
        path.addCurve(to: CGPoint(x: w * 0.1 - (lfOffset * 10), y: h * 0.4),
                      control1: CGPoint(x: w * 0.1, y: h * 0.75),
                      control2: CGPoint(x: 0, y: h * 0.6))
        
        // Back to top
        path.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.1),
                      control1: CGPoint(x: 0, y: h * 0.2),
                      control2: CGPoint(x: w * 0.2, y: h * 0.1))
        
        return path
    }
}

struct CreatureView: View {
    let creature: Creature
    var size: CGFloat = 200
    var isWalking: Bool = false
    
    @State private var walkCycle: CGFloat = 0
    @State private var isBlinking = false
    @State private var blushOpacity = 0.3
    @State private var hearts: [Heart] = []
    @State private var petLastPos: CGPoint = .zero
    
    var body: some View {
        ZStack {
            // Floating Hearts
            ForEach(hearts) { heart in
                Image(systemName: "heart.fill")
                    .foregroundStyle(AppColors.pastelPink)
                    .font(.system(size: 24))
                    .position(heart.position)
                    .scaleEffect(heart.scale)
                    .opacity(heart.opacity)
            }
            
            ZStack {
                // Unified Bumpy Body with 4-point walk offsets
                UnifiedBodyShape(
                    lfOffset: isWalking ? sin(walkCycle) : 0,
                    rfOffset: isWalking ? sin(walkCycle + .pi) : 0,
                    lbOffset: isWalking ? sin(walkCycle + .pi/2) : 0,
                    rbOffset: isWalking ? sin(walkCycle + 1.5 * .pi) : 0
                )
                .fill(
                    RadialGradient(
                        colors: [creature.color, creature.color.opacity(0.7)],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: size
                    )
                )
                .overlay(
                    UnifiedBodyShape(
                        lfOffset: isWalking ? sin(walkCycle) : 0,
                        rfOffset: isWalking ? sin(walkCycle + .pi) : 0,
                        lbOffset: isWalking ? sin(walkCycle + .pi/2) : 0,
                        rbOffset: isWalking ? sin(walkCycle + 1.5 * .pi) : 0
                    )
                    .stroke(Color.white.opacity(0.4), lineWidth: 3)
                    .padding(4)
                    .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center))
                )
                .frame(width: size, height: size)
                .offset(y: isWalking ? abs(sin(walkCycle * 2)) * -5 : 0) // Body bounce
                
                // Details
                Group {
                    if creature.pattern == .spots {
                        Circle().fill(Color.white.opacity(0.15)).frame(width: size * 0.15).offset(x: -size * 0.1, y: size * 0.15)
                    }
                    
                    HStack(spacing: size * 0.4) {
                        Circle().fill(AppColors.pastelPink).frame(width: size * 0.1).blur(radius: 3).opacity(blushOpacity)
                        Circle().fill(AppColors.pastelPink).frame(width: size * 0.1).blur(radius: 3).opacity(blushOpacity)
                    }
                    .offset(y: size * 0.05)
                    
                    HStack(spacing: size * 0.2) {
                        EyeView(isBlinking: isBlinking, size: size * 0.14)
                        EyeView(isBlinking: isBlinking, size: size * 0.14)
                    }
                    .offset(y: -size * 0.05)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 10).onChanged { handlePetting(at: $0.location) }
            )
        }
        .onAppear {
            startCycles()
        }
    }
    
    private func startCycles() {
        withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
            blushOpacity = 0.5
        }
        
        // Smoothly advance walk cycle
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
            if isWalking {
                walkCycle += 0.15
            } else {
                walkCycle = 0
            }
        }
        
        Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { _ in
            withAnimation(.easeInOut(duration: 0.1)) { isBlinking = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.easeInOut(duration: 0.1)) { isBlinking = false }
            }
        }
    }
    
    private func handlePetting(at location: CGPoint) {
        let dist = hypot(location.x - petLastPos.x, location.y - petLastPos.y)
        if dist > 35 {
            petLastPos = location
            creature.pet()
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            spawnHeart(at: location)
        }
    }
    
    private func spawnHeart(at location: CGPoint) {
        let newHeart = Heart(position: location)
        hearts.append(newHeart)
        withAnimation(.easeOut(duration: 1.2)) {
            if let idx = hearts.firstIndex(where: { $0.id == newHeart.id }) {
                hearts[idx].position.y -= 80
                hearts[idx].opacity = 0
                hearts[idx].scale = 1.4
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            hearts.removeAll(where: { $0.id == newHeart.id })
        }
    }
}
// EyeView and Heart remain the same, I'll keep them in the file.
struct EyeView: View {
    let isBlinking: Bool
    let size: CGFloat
    var body: some View {
        ZStack {
            if isBlinking {
                Capsule().fill(Color.black.opacity(0.8)).frame(width: size, height: 4)
            } else {
                Circle().fill(Color.black).frame(width: size, height: size)
                Circle().fill(Color.white).frame(width: size * 0.35, height: size * 0.35).offset(x: -size * 0.2, y: -size * 0.2)
                Circle().fill(Color.white.opacity(0.4)).frame(width: size * 0.15, height: size * 0.15).offset(x: size * 0.2, y: size * 0.2)
            }
        }
    }
}
struct Heart: Identifiable {
    let id = UUID()
    var position: CGPoint
    var opacity: Double = 1.0
    var scale: CGFloat = 1.0
}
