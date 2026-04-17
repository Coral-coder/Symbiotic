import Foundation
import RealityKit
import ARKit
import Combine
import SwiftUI

@MainActor
class RealitySceneManager: ObservableObject {
    var arView: ARView
    var creatureEntity: Entity?
    var natureEntities: [Entity] = []
    var rainEntities: [Entity] = []
    
    // CAMERA RIG
    let cameraPivot = Entity()
    let camera = PerspectiveCamera()
    
    @Published var weather: WeatherState = .sunny
    
    enum WeatherState {
        case sunny, stormy
    }
    
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        self.arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        
        // Premium Environment Setup
        arView.environment.background = .color(.init(red: 0.5, green: 0.8, blue: 1.0, alpha: 1.0)) // Sky Blue
        
        setupEnvironment()
        startEnvironmentalSimulation()
        generateHighFidelityWorld()
    }
    
    private func startEnvironmentalSimulation() {
        Timer.publish(every: 1/60, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.updateWind()
        }.store(in: &cancellables)
        
        Timer.publish(every: 60.0, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.cycleWeather()
        }.store(in: &cancellables)
    }
    
    private func cycleWeather() {
        let roll = Double.random(in: 0...1)
        if roll > 0.7 {
            self.weather = .stormy
            self.startRain()
            self.seekShelter()
        } else {
            self.weather = .sunny
            self.stopRain()
        }
    }
    
    private func setupEnvironment() {
        let groundMesh = MeshResource.generatePlane(width: 40, depth: 40)
        var groundMat = PhysicallyBasedMaterial()
        groundMat.baseColor = .init(tint: .init(red: 0.15, green: 0.45, blue: 0.1, alpha: 1.0))
        groundMat.roughness = 0.8
        
        let groundEntity = ModelEntity(mesh: groundMesh, materials: [groundMat])
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(groundEntity)
        arView.scene.addAnchor(anchor)
        
        // SUN LIGHT
        let sun = DirectionalLight()
        sun.light.intensity = 5000
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 30, depthBias: 2.0)
        let sunAnchor = AnchorEntity(world: [10, 20, 10])
        sunAnchor.look(at: .zero, from: [10, 20, 10], relativeTo: nil)
        sunAnchor.addChild(sun)
        arView.scene.addAnchor(sunAnchor)
        
        // AMBIENT FALLBACK (Point Light high up)
        let fillLight = PointLight()
        fillLight.light.intensity = 1000
        let fillAnchor = AnchorEntity(world: [0, 20, 0])
        fillAnchor.addChild(fillLight)
        arView.scene.addAnchor(fillAnchor)
        
        // BACK LIGHT (Rim lighting for high-fidelity)
        let rimLight = DirectionalLight()
        rimLight.light.intensity = 1500
        rimLight.light.color = .init(white: 0.8, alpha: 1.0)
        let rimAnchor = AnchorEntity(world: [-10, 15, -10])
        rimAnchor.look(at: .zero, from: [-10, 15, -10], relativeTo: nil)
        rimAnchor.addChild(rimLight)
        arView.scene.addAnchor(rimAnchor)
        
        // SETUP CAMERA RIG
        camera.camera.fieldOfViewInDegrees = 60
        camera.position = [0, 5, 12]
        camera.look(at: .zero, from: [0, 5, 12], relativeTo: nil)
        
        cameraPivot.addChild(camera)
        let camAnchor = AnchorEntity(world: .zero)
        camAnchor.addChild(cameraPivot)
        arView.scene.addAnchor(camAnchor)
    }
    
    private func generateHighFidelityWorld() {
        let natureAnchor = AnchorEntity(world: .zero)
        for _ in 0..<15 {
            let tree = createProceduralTree()
            let x = Float.random(in: -15...15)
            let z = Float.random(in: -15...15)
            tree.position = [x, 0, z]
            tree.scale = [1, 1, 1] * Float.random(in: 0.7...1.3)
            tree.orientation = simd_quatf(angle: Float.random(in: 0...2 * .pi), axis: [0, 1, 0])
            natureAnchor.addChild(tree)
            self.natureEntities.append(tree)
        }
        arView.scene.addAnchor(natureAnchor)
    }
    
    private func createProceduralTree() -> Entity {
        let root = Entity()
        let trunkMesh = MeshResource.generateBox(size: [0.3, 4, 0.3])
        var trunkMat = PhysicallyBasedMaterial()
        trunkMat.baseColor = .init(tint: .init(red: 0.3, green: 0.2, blue: 0.1, alpha: 1.0))
        trunkMat.roughness = 1.0
        let trunk = ModelEntity(mesh: trunkMesh, materials: [trunkMat])
        trunk.position.y = 2
        root.addChild(trunk)
        
        let leafMesh = MeshResource.generateSphere(radius: 1.2)
        var leafMat = PhysicallyBasedMaterial()
        leafMat.baseColor = .init(tint: .init(red: 0.1, green: 0.5, blue: 0.1, alpha: 1.0))
        leafMat.roughness = 0.8
        
        for i in 0..<5 {
            let foliage = ModelEntity(mesh: leafMesh, materials: [leafMat])
            let offset: Float = 0.8
            foliage.position = [
                Float.random(in: -offset...offset),
                Float(4.0 + Double(i) * 0.5),
                Float.random(in: -offset...offset)
            ]
            foliage.scale = [1, 0.8, 1] * Float.random(in: 0.8...1.2)
            root.addChild(foliage)
        }
        return root
    }
    
    private func startRain() {
        guard rainEntities.isEmpty else { return }
        let rainAnchor = AnchorEntity(world: .zero)
        let rainMesh = MeshResource.generateBox(size: [0.005, 0.2, 0.005])
        var rainMat = PhysicallyBasedMaterial()
        rainMat.baseColor = .init(tint: .white.withAlphaComponent(0.3))
        rainMat.roughness = 0.0
        
        for _ in 0..<300 {
            let drop = ModelEntity(mesh: rainMesh, materials: [rainMat])
            drop.position = [Float.random(in: -20...20), Float.random(in: 0...15), Float.random(in: -20...20)]
            rainAnchor.addChild(drop)
            rainEntities.append(drop)
        }
        rainAnchor.name = "rainRoot"
        arView.scene.addAnchor(rainAnchor)
        
        Timer.publish(every: 1/60, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.updateRain()
        }.store(in: &cancellables)
    }
    
    private func stopRain() {
        arView.scene.anchors.first(where: { $0.name == "rainRoot" })?.removeFromParent()
        rainEntities.removeAll()
    }
    
    private func updateRain() {
        for drop in rainEntities {
            drop.position.y -= 0.6
            if drop.position.y < 0 { drop.position.y = 15 }
        }
    }
    
    func triggerLightning() {
        guard let sunAnchor = arView.scene.anchors.first(where: { $0.children.first(where: { $0 is DirectionalLight }) != nil }),
              let sun = sunAnchor.children.first as? DirectionalLight else { return }
        let original = sun.light.intensity
        sun.light.intensity = 20000
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            sun.light.intensity = original
        }
    }
    
    private func updateWind() {
        let time = Float(Date().timeIntervalSince1970)
        let intensity: Float = weather == .sunny ? 0.03 : 0.12
        let frequency: Float = weather == .sunny ? 1.0 : 4.0
        for tree in natureEntities {
            let sway = sin(time * frequency + tree.position.x) * intensity
            tree.orientation = simd_quatf(angle: sway, axis: [1, 0, 1])
        }
    }
    
    func seekShelter() {
        guard let creature = creatureEntity, !natureEntities.isEmpty else { return }
        let nearestTree = natureEntities.min(by: { 
            length(creature.position - $0.position) < length(creature.position - $1.position)
        })
        if let tree = nearestTree {
            let targetPos = tree.position + [0.5, 0, 0]
            var transform = creature.transform
            transform.translation = targetPos
            creature.move(to: transform, relativeTo: nil, duration: 2.5, timingFunction: .easeInOut)
        }
    }
    
    func addCreature(color: UIColor) {
        arView.scene.anchors.first(where: { $0.name == "creatureAnchor" })?.removeFromParent()
        let creatureAnchor = AnchorEntity(world: .zero)
        creatureAnchor.name = "creatureAnchor"
        
        // 1. Generate Pastel Gradient Texture
        let gradientTexture = generateGradientTexture()
        
        // 2. Gel Blob Body (Spherical but squishy)
        let bodyMesh = MeshResource.generateSphere(radius: 0.8)
        var bodyMat = PhysicallyBasedMaterial()
        bodyMat.baseColor = .init(texture: .init(gradientTexture))
        bodyMat.roughness = 0.2
        bodyMat.metallic = 0.0
        bodyMat.blending = .transparent(opacity: 0.85)
        
        let body = ModelEntity(mesh: bodyMesh, materials: [bodyMat])
        body.scale = [1, 0.9, 1] // Slightly squished
        body.position.y = 0.7
        creatureAnchor.addChild(body)
        
        // 3. Expressive Face Rig
        addFaceToCreature(body)
        
        arView.scene.addAnchor(creatureAnchor)
        self.creatureEntity = body
        
        // 4. Start Breathing Animation
        startBreathingAnimation(body)
    }
    
    private func generateGradientTexture() -> TextureResource {
        let size = CGSize(width: 256, height: 256)
        let renderer = ImageRenderer(content: 
            Rectangle()
                .fill(LinearGradient(colors: [Color(red: 0.7, green: 0.85, blue: 1.0), Color(red: 1.0, green: 0.75, blue: 0.85)], startPoint: .top, endPoint: .bottom))
                .frame(width: size.width, height: size.height)
        )
        
        if let cgImage = renderer.cgImage {
            do {
                return try TextureResource.generate(from: cgImage, options: .init(semantic: .color))
            } catch {
                print("Texture generation error: \(error)")
            }
        }
        
        // Fallback solid color texture if renderer fails
        return try! TextureResource.load(named: "fallback") // Should ideally never hit
    }
    
    private func addFaceToCreature(_ body: Entity) {
        // Large Glossy Eyes
        let eyeMesh = MeshResource.generateSphere(radius: 0.12)
        var eyeMat = PhysicallyBasedMaterial()
        eyeMat.baseColor = .init(tint: .black)
        eyeMat.roughness = 0.05
        
        let lEye = ModelEntity(mesh: eyeMesh, materials: [eyeMat])
        lEye.position = [-0.25, 0.2, 0.7]
        body.addChild(lEye)
        
        let rEye = ModelEntity(mesh: eyeMesh, materials: [eyeMat])
        rEye.position = [0.25, 0.2, 0.7]
        body.addChild(rEye)
        
        // Rosy Cheeks
        let cheekMesh = MeshResource.generateSphere(radius: 0.1)
        var cheekMat = PhysicallyBasedMaterial()
        cheekMat.baseColor = .init(tint: UIColor(red: 1.0, green: 0.4, blue: 0.6, alpha: 0.5))
        cheekMat.blending = .transparent(opacity: 0.5)
        
        let lCheek = ModelEntity(mesh: cheekMesh, materials: [cheekMat])
        lCheek.position = [-0.45, 0.05, 0.65]
        lCheek.scale = [1, 0.6, 1]
        body.addChild(lCheek)
        
        let rCheek = ModelEntity(mesh: cheekMesh, materials: [cheekMat])
        rCheek.position = [0.45, 0.05, 0.65]
        rCheek.scale = [1, 0.6, 1]
        body.addChild(rCheek)
        
        // Subtle Smile (Using a small plane with a path-drawn texture)
        addSmile(body)
    }
    
    private func addSmile(_ body: Entity) {
        let size = CGSize(width: 128, height: 64)
        let renderer = ImageRenderer(content:
            Path { path in
                path.move(to: CGPoint(x: 20, y: 20))
                path.addQuadCurve(to: CGPoint(x: 108, y: 20), control: CGPoint(x: 64, y: 45))
            }
            .stroke(Color.black.opacity(0.6), lineWidth: 4)
            .frame(width: size.width, height: size.height)
        )
        
        if let cgImage = renderer.cgImage, let tex = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color)) {
            let smileMesh = MeshResource.generatePlane(width: 0.4, height: 0.2)
            var smileMat = PhysicallyBasedMaterial()
            smileMat.baseColor = .init(texture: .init(tex))
            smileMat.blending = .transparent(opacity: 0.8)
            
            let smile = ModelEntity(mesh: smileMesh, materials: [smileMat])
            smile.position = [0, 0.05, 0.76]
            smile.orientation = simd_quatf(angle: 0.2, axis: [1, 0, 0])
            body.addChild(smile)
        }
    }
    
    private func startBreathingAnimation(_ entity: Entity) {
        let baseScale = entity.scale
        let pulseScale = baseScale * 1.05
        
        func pulse() {
            entity.move(to: Transform(scale: pulseScale, rotation: entity.orientation, translation: entity.position), relativeTo: nil, duration: 2.0, timingFunction: .easeInOut)
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                entity.move(to: Transform(scale: baseScale, rotation: entity.orientation, translation: entity.position), relativeTo: nil, duration: 2.0, timingFunction: .easeInOut)
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    pulse()
                }
            }
        }
        
        pulse()
    }
}
