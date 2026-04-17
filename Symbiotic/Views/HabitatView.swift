import SwiftUI

struct HabitatView: View {
    let creature: Creature
    @State private var position: CGPoint = .zero
    @State private var isWalking: Bool = false
    @State private var facingRight: Bool = true
    @State private var depthScale: CGFloat = 1.0
    @State private var isNight: Bool = false
    
    let floorWidth: CGFloat = 360
    let floorHeight: CGFloat = 220
    
    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Background sky & parallax
                HabitatBackground(isNight: isNight)
                    .ignoresSafeArea()
                
                // Detailed Landscape (Trees, Bushes)
                ZStack {
                    if isNight {
                        BedroomFidelityLayout()
                    } else {
                        GardenFidelityLayout()
                    }
                }
                .offset(y: -40)
                
                // Living Floor Space
                ZStack {
                    // Perspective Floor
                    RoundedRectangle(cornerRadius: 60)
                        .fill(isNight ? Color.black.opacity(0.3) : Color.white.opacity(0.2))
                        .frame(width: floorWidth, height: floorHeight)
                        .rotation3DEffect(.degrees(65), axis: (x: 1, y: 0, z: 0))
                        .offset(y: 120)
                    
                    // Shadow locked to creature floor-pos
                    Ellipse()
                        .fill(Color.black.opacity(0.12))
                        .frame(width: 100 * depthScale, height: 35 * depthScale)
                        .scaleEffect(isWalking ? 1.05 : 1.0)
                        .offset(x: position.x, y: position.y + (120 * depthScale))
                        .blur(radius: 6)
                }
                
                // The Creature
                CreatureView(creature: creature, size: 180 * depthScale, isWalking: isWalking)
                    .scaleEffect(x: facingRight ? 1 : -1)
                    .offset(x: position.x, y: position.y + 20)
                    .zIndex(position.y + 1000) // Basic depth sorting
                
            }
            .onAppear {
                checkTime()
                wander()
            }
        }
    }
    
    private func checkTime() {
        let hour = Calendar.current.component(.hour, from: Date())
        isNight = (hour < 6 || hour >= 19)
    }
    
    private func wander() {
        guard !isWalking else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 2...5)) {
            moveToRandomPoint()
        }
    }
    
    private func moveToRandomPoint() {
        let nextX = CGFloat.random(in: -floorWidth * 0.35...floorWidth * 0.35)
        let nextY = CGFloat.random(in: -floorHeight * 0.3...floorHeight * 0.3)
        let target = CGPoint(x: nextX, y: nextY)
        
        let dist = hypot(target.x - position.x, target.y - position.y)
        let duration = dist / 40.0
        
        facingRight = target.x > position.x
        isWalking = true
        
        withAnimation(.linear(duration: duration)) {
            position = target
            depthScale = 0.75 + ( (target.y + floorHeight/2) / floorHeight ) * 0.5
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            isWalking = false
            wander()
        }
    }
}

// MARK: - Environmental Props

struct GardenFidelityLayout: View {
    var body: some View {
        ZStack {
            // Far Background Hills
            Circle().fill(Color(hex: "ccfccb")).frame(width: 800).offset(x: -250, y: 350)
            Circle().fill(Color(hex: "98ee99")).frame(width: 600).offset(x: 200, y: 400)
            
            // Detailed Trees
            DetailedTreeView(color: .green).offset(x: -140, y: 20).scaleEffect(0.9)
            DetailedTreeView(color: Color(hex: "7ebd7e")).offset(x: 160, y: 50).scaleEffect(1.1)
            
            // Scattered Bushes
            BushCluster().offset(x: -80, y: 150).scaleEffect(0.6)
            BushCluster().offset(x: 120, y: 180).scaleEffect(0.8)
            
            // Grass Tufts
            ForEach(0..<15) { i in
                GrassTuft()
                    .offset(x: sin(Double(i)) * 150, y: cos(Double(i)) * 50 + 200)
                    .opacity(0.6)
            }
        }
    }
}

struct BedroomFidelityLayout: View {
    var body: some View {
        ZStack {
            // Window with Moon
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.4)).frame(width: 140, height: 180)
                Circle().fill(.white).frame(width: 40).offset(x: 20, y: -40).blur(radius: 5)
            }
            .offset(x: -100, y: -150)
            
            // Styled Bed
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(Color(hex: "4a4d6b")).frame(width: 200, height: 100)
                RoundedRectangle(cornerRadius: 15).fill(Color.white.opacity(0.1)).frame(width: 180, height: 40).offset(y: -20)
            }
            .offset(x: 100, y: 100)
            
            // Glowing Lamp
            VStack(spacing: 0) {
                Circle().fill(.yellow).frame(width: 30).blur(radius: 10).opacity(0.8)
                Capsule().fill(Color.gray).frame(width: 8, height: 40)
            }
            .offset(x: 160, y: 30)
        }
    }
}

struct DetailedTreeView: View {
    let color: Color
    var body: some View {
        VStack(spacing: -10) {
            ZStack {
                Circle().fill(color).frame(width: 80).offset(x: -20, y: 20)
                Circle().fill(color.opacity(0.8)).frame(width: 90).offset(x: 20, y: 0)
                Circle().fill(color.opacity(0.9)).frame(width: 70).offset(x: 0, y: -30)
            }
            Rectangle()
                .fill(LinearGradient(colors: [Color(hex: "6d4c41"), Color(hex: "3e2723")], startPoint: .top, endPoint: .bottom))
                .frame(width: 15, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
    }
}

struct BushCluster: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: "81c784")).frame(width: 60).offset(x: -20)
            Circle().fill(Color(hex: "66bb6a")).frame(width: 70).offset(x: 15, y: 10)
            Circle().fill(Color(hex: "a5d6a7")).frame(width: 50).offset(x: 0, y: -20)
        }
    }
}

struct GrassTuft: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            Capsule().fill(Color.green.opacity(0.4)).frame(width: 2, height: 8)
            Capsule().fill(Color.green.opacity(0.6)).frame(width: 2, height: 12)
            Capsule().fill(Color.green.opacity(0.4)).frame(width: 2, height: 6)
        }
    }
}

struct HabitatBackground: View {
    let isNight: Bool
    var body: some View {
        LinearGradient(
            colors: isNight ? [Color(hex: "0f0c29"), Color(hex: "302b63"), Color(hex: "24243e")] : [Color(hex: "d4fcff"), Color(hex: "ffffff")],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
