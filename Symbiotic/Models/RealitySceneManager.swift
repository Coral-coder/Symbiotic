import Foundation
import RealityKit
import ARKit
import Combine
import SwiftUI
import GameplayKit
import Speech
import AVFoundation
import AVKit

// MARK: - Reality Scene Manager
@MainActor
class RealitySceneManager: ObservableObject {
    var arView: ARView
    var creatureEntity: Entity?
    var natureEntities: [Entity] = []
    var horizontalObstacles: [Entity] = [] // Whitelist: Walls, Trees, Pole, Ball
    private var sunLight: DirectionalLight?
    private var rainEmitter: Entity?
    private var fireflyEmitter: Entity?
    var creatureModel: Creature? // Back-reference for sentience and stats
    var rainEntities: [Entity] = []
    var fireflyEntities: [Entity] = []
    var grassPatches: [Entity] = []
    private var rockTexture: TextureResource?
    private var thatchTexture: TextureResource?
    private var umbrellaTexture: TextureResource?
    private var skyTextureSunny: TextureResource?
    private var skyTextureStormy: TextureResource?
    private var skySunnyEntity: ModelEntity?
    private var skyStormyEntity: ModelEntity?
    private var shelterEntity: Entity?
    private var dirtBaseEntity: ModelEntity?
    private var dirtTexture: TextureResource?
    private var groundTexture: TextureResource?
    private var groundEntity: ModelEntity?
    
    // Environment Tracking
    var currentEnvironment: HabitatEnvironment = GardenEnvironment()
    
    // Smooth Transitions
    private var weatherTransition: Float = 0.0 // 0 = Sunny, 1 = Stormy
    private var currentWindIntensity: Float = 0.03
    private var currentWindFrequency: Float = 1.0
    private var currentWindPhase: Float = 0
    private var lightningLight: DirectionalLight?
    private var lightningIntensity: Float = 0
    
    // CAMERA RIG
    let cameraPivot = Entity()
    let camera = PerspectiveCamera()
    
    enum CameraMode {
        case follow, freeform
    }
    @Published var cameraMode: CameraMode = .follow
    @Published var debugStatus: String = ""
    
    enum FacialExpression {
        case idle, happy, surprised, determined, sleepy
    }
    
    // AI & ANIMATION STATE
    var targetPosition: SIMD3<Float>?
    private var isWalking = false
    private var isWaitingForNextTarget = false
    private var isChasingBall = false
    private var currentExpression: FacialExpression = .idle
    private var locomotionVelocity: SIMD3<Float> = .zero
    private var creatureBodyMaterial: PhysicallyBasedMaterial?
    private var gaitProgress: Float = 0
    private var currentFacingAngle: Float = 0
    private var idleProgress: Float = 0
    private var limbs: [Entity] = []
    private var mouthEntity: ModelEntity?
    private var eyeEntities: [Entity] = [] // [LEye, REye, LSleep, RSleep]
    private var blushEntities: [Entity] = []
    @Published var currentNeeds: (hunger: Double, energy: Double, happiness: Double) = (1.0, 1.0, 1.0)
    
    // THOUGHT & SPEECH ENGINE
    private var speechBubbleEntity: Entity?
    private var thoughtBubbleEntity: Entity?
    private var lastThoughtUpdate: Date = .distantPast
    private var lastPosition: SIMD3<Float> = .zero
    private var stuckFrames: Int = 0
    private var liveNewsHeadlines: [String] = []
    
    // SURVIVAL & INTERACTION STATE
    private var ballEntity: ModelEntity?
    private var isSleeping = false
    private var isHappyJumping = false
    private var activeFoodPellets: [Entity] = []
    private var wildflowerEntities: [Entity] = []
    private var currentObjective: AIObjective = .wander
    
    enum AIObjective {
        case wander, play, seekFood, seekSleep, seekShelter
    }
    
    // DEBUG VISUALS
    private var creatureGlow: PointLight?
    private var waterEntity: ModelEntity?
    private var wavePhase: Float = 0
    private var cycleFrameCount: Int = 0
    private var cloudEntities: [(entity: Entity, speed: Float, angle: Float)] = [] // 3D floating clouds
    
    // DEBUG TOGGLES FOR USDZ ASSETS
    static let enableUSDZTrees = false
    static let enableUSDZFish = true
    
    // USDZ ASSET TEMPLATES
    private var treeTemplates: [Entity] = []
    private var fishTemplates: [Entity] = []
    private var activeFishEntities: [(entity: Entity, speed: Float, center: SIMD3<Float>)] = []
    
    // MOOD AESTHETICS
    private var aestheticsUpdateFrame: Int = 0
    private var currentMoodColors: [UIColor] = [
        UIColor(red: 0.55, green: 0.80, blue: 1.00, alpha: 1.0),
        UIColor(red: 0.85, green: 0.65, blue: 0.95, alpha: 1.0),
        UIColor(red: 1.00, green: 0.95, blue: 1.00, alpha: 1.0)
    ]
    
    // NOISE FOR HILLS (Adjusted for "Hillier" feel: Lower frequency = Broader hills)
    private var noiseSource: GKPerlinNoiseSource!
    private var noise: GKNoise!
    
    // Deterministic random generator for trees/rocks
    private var randomSource: GKMersenneTwisterRandomSource!
    private func randomFloat(in range: ClosedRange<Float>) -> Float {
        let val = randomSource.nextUniform()
        return range.lowerBound + val * (range.upperBound - range.lowerBound)
    }
    
    @Published var weather: WeatherState = .sunny
    
    enum WeatherState {
        case sunny, stormy
    }
    
    private var cancellables = Set<AnyCancellable>()
    
    // COLLISION GROUPS
    private let groundGroup = CollisionGroup(rawValue: 1 << 0)
    private let creatureGroup = CollisionGroup(rawValue: 1 << 1)
    private let environmentGroup = CollisionGroup(rawValue: 1 << 2)
    private let itemGroup = CollisionGroup(rawValue: 1 << 3)
    
    @Published var isLoaded = false
    
    init() {
        self.arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        arView.renderOptions.insert(.disableHDR) // Disable default HDR to manually control lighting
        
        // Load Assets
        self.rockTexture = try? TextureResource.load(contentsOf: URL(fileURLWithPath: currentEnvironment.rockTexturePath))
        self.thatchTexture = try? TextureResource.load(contentsOf: URL(fileURLWithPath: currentEnvironment.thatchTexturePath))
        self.skyTextureSunny = loadTexture(at: currentEnvironment.skyTextureSunnyPath)
        self.skyTextureStormy = loadTexture(at: currentEnvironment.skyTextureStormyPath)
        
        let dirtPath = "/Users/arakirley/.gemini/antigravity/brain/9a07ccd8-bd5b-41af-903b-d9cf88df4525/rocky_dirt_foundation_texture_1777069324535.png"
        self.dirtTexture = loadTexture(at: dirtPath)
        
        let grassPath = "/Users/arakirley/.gemini/antigravity/brain/9a07ccd8-bd5b-41af-903b-d9cf88df4525/ultra_vibrant_grass_texture_1777069312456.png"
        self.groundTexture = loadTexture(at: grassPath)
        
        let existingUmbrellaPath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/blue_white_striped_umbrella_texture_1776598983271.png"
        self.umbrellaTexture = try? TextureResource.load(contentsOf: URL(fileURLWithPath: existingUmbrellaPath))
        
        startEnvironmentalSimulation()
        
        Task {
            self.liveNewsHeadlines = await NewsService.shared.fetchLatestNews()
            await MainActor.run {
                self.loadUSDZAssets()
            }
        }
    }
    
    private func loadUSDZAssets() {
        let basePath = "/Users/arakirley/Vibes/Symbiotic/Symbiotic/Resources/"
        
        func extractTemplates(from filename: String) -> [Entity] {
            var url: URL? = nil
            if let bundleUrl = Bundle.main.url(forResource: filename, withExtension: nil) {
                url = bundleUrl
            } else {
                url = URL(fileURLWithPath: basePath + filename)
            }
            do {
                let rootEntity = try Entity.load(contentsOf: url!)
                var results: [Entity] = []
                
                // RECURSIVE DISCOVERY: Find nodes that represent actual objects (Palm, Banana, Fish, etc.)
                func findLeaves(in entity: Entity) {
                    let name = entity.name.lowercased()
                    
                    // EXPLICIT BLOCK: Kill the blue sphere!
                    if name.contains("circle") || name.contains("backdrop") || name.contains("bg_") || name.contains("sky") {
                        print("   🚫 Blocking utility node: \(entity.name)")
                        return
                    }
                    
                    // If the node name looks like a specific asset (Static Mesh or Tree), take it.
                    // Common prefixes in this pack: SM_, tree_, Fish_
                    if name.contains("sm_") || name.contains("tree_") || name.contains("fish_") || name.contains("plant_") {
                        
                        // AGGRESSIVE FILTER: Monstera and Ferns have overlapping alpha that causes "box" glitches in RealityKit.
                        // We will skip them and only use the cleaner Palm and Banana assets.
                        if name.contains("monstera") || name.contains("fern") {
                            print("   🧹 Removing glitchy foliage node: \(entity.name)")
                            return
                        }
                        
                        // Reset and prepare for template use
                        entity.position = .zero
                        entity.scale = [1, 1, 1]
                        
                        // MATERIAL FIX: Remove white "glow" halos from transparent leaves
                        func applyMaterialFix(to node: Entity) {
                            if let model = node as? ModelEntity {
                                var fixedMaterials: [RealityKit.Material] = []
                                for mat in model.model?.materials ?? [] {
                                    if var pbr = mat as? PhysicallyBasedMaterial {
                                        pbr.specular = .init(floatLiteral: 0.0)
                                        pbr.clearcoat = .init(floatLiteral: 0.0)
                                        pbr.roughness = .init(floatLiteral: 0.8)
                                        pbr.blending = .transparent(opacity: .init(floatLiteral: 1.0))
                                        fixedMaterials.append(pbr)
                                    } else {
                                        fixedMaterials.append(mat)
                                    }
                                }
                                model.model?.materials = fixedMaterials
                            }
                            for child in node.children { applyMaterialFix(to: child) }
                        }
                        applyMaterialFix(to: entity)
                        
                        let bounds = entity.visualBounds(relativeTo: entity)
                        let maxDim = max(bounds.max.x - bounds.min.x, max(bounds.max.y - bounds.min.y, bounds.max.z - bounds.min.z))
                        
                        if maxDim > 0.05 { // Ensure it's not an empty container
                            var targetSize: Float = 1.0
                            if filename.lowercased().contains("fish") { targetSize = 0.5 }
                            else if filename.lowercased().contains("tropical") || name.contains("palm") || name.contains("banana") { targetSize = 6.0 } // Back to 6m height
                            else { targetSize = 0.8 } // Back to original plant size
                            
                            entity.scale = [1, 1, 1] * (targetSize / maxDim)
                            results.append(entity)
                            print("   🌴 Extracted: \(entity.name) (\(String(format: "%.1f", targetSize))m)")
                            return // Found a leaf, don't go deeper into its sub-meshes
                        }
                    }
                    
                    // Otherwise, keep looking deeper
                    for child in entity.children {
                        findLeaves(in: child)
                    }
                }
                
                findLeaves(in: rootEntity)
                
                print("✅ Successfully loaded \(filename) - Extracted \(results.count) templates")
                return results.isEmpty ? [rootEntity] : results
            } catch {
                print("❌ Failed to load \(filename): \(error)")
                return []
            }
        }
        
        print("🛠️ Loading USDZ Assets: Trees=\(Self.enableUSDZTrees), Fish=\(Self.enableUSDZFish)")
        
        if Self.enableUSDZTrees {
            self.treeTemplates = extractTemplates(from: "Tropical_Plants_Pack_M02P.usdz")
        } else {
            self.treeTemplates = []
        }
        
        if Self.enableUSDZFish {
            self.fishTemplates = extractTemplates(from: "Lowpoly_fish_pack.usdz")
        } else {
            self.fishTemplates = []
        }
    }
    
    func rebuildWorld() {
        isLoaded = false
        arView.scene.anchors.removeAll()
        
        // Reset tracking arrays
        natureEntities.removeAll()
        fireflyEntities.removeAll()
        rainEntities.removeAll()
        grassPatches.removeAll()
        activeFoodPellets.removeAll()
        horizontalObstacles.removeAll()
        limbs.removeAll()
        activeFishEntities.removeAll()
        ballEntity = nil
        creatureEntity = nil
        speechBubbleEntity = nil
        shelterEntity = nil
        cloudEntities.removeAll()
        
        Task {
            // Artificial delay to let the UI display the loading screen gracefully
            try? await Task.sleep(nanoseconds: 500_000_000)
            await MainActor.run {
                self.loadUSDZAssets() // Reload templates based on latest Settings toggles
                setupEnvironment()
                addSkybox()
                generateHighFidelityWorld()
                if let creature = self.creatureModel {
                    addCreature(creature) // Re-add creature if it was active
                }
                spawnBeachBall()
                isLoaded = true
            }
        }
    }
    
    private func addSkybox() {
        // 1. SUNNY SKY (Inner Sphere)
        let skyMesh = MeshResource.generateSphere(radius: 1900)
        var skyMat = UnlitMaterial()
        if let tex = skyTextureSunny {
            skyMat.color = .init(tint: .white, texture: .init(tex))
        } else {
            skyMat.color = .init(tint: .white, texture: .init(generateProceduralSky()))
        }
        let skySunny = ModelEntity(mesh: skyMesh, materials: [skyMat])
        skySunny.scale = [-1, 1, 1] // Invert normals
        self.skySunnyEntity = skySunny
        
        // 2. STORMY SKY (Outer Sphere)
        let stormyMesh = MeshResource.generateSphere(radius: 2000)
        var stormyMat = UnlitMaterial()
        if let tex = skyTextureStormy {
            stormyMat.color = .init(texture: .init(tex))
        } else {
            stormyMat.color = .init(tint: .darkGray)
        }
        let skyStormy = ModelEntity(mesh: stormyMesh, materials: [stormyMat])
        skyStormy.scale = [-1, 1, 1] // Invert normals
        self.skyStormyEntity = skyStormy
        
        let skyAnchor = AnchorEntity(world: .zero)
        skyAnchor.addChild(skyStormy)
        skyAnchor.addChild(skySunny)
        arView.scene.addAnchor(skyAnchor)
        
        updateSkyboxForWeather()
    }
    
    private func updateSkyboxForWeather() {
        // This is now handled continuously in updateEnvironmentTransitions()
    }
    
    private func updateEnvironmentTransitions() {
        // Target 0.0 for Sunny, 1.0 for Stormy
        let targetWeatherValue: Float = weather == .stormy ? 1.0 : 0.0
        weatherTransition = simd_mix(weatherTransition, targetWeatherValue, 0.01) // Smooth 5-10 sec drift
        
        // Current Wind State Interpolation
        let targetWindInt: Float = weather == .stormy ? 0.12 : 0.03
        let targetWindFreq: Float = weather == .stormy ? 4.0 : 1.0
        currentWindIntensity = simd_mix(currentWindIntensity, targetWindInt, 0.02)
        currentWindFrequency = simd_mix(currentWindFrequency, targetWindFreq, 0.02)
        
        // 1. BLEND SKYBOXES
        // We fade the inner (sunny) skybox out to reveal the stormy sky behind it
        if let sky = skySunnyEntity {
            let opacity = Float(1.0 - weatherTransition)
            
            // Use OpacityComponent instead of material alpha to prevent RealityKit from permanently 
            // placing the skybox into the transparent sorting queue (which overwrites the water)
            if var opacityComp = sky.components[OpacityComponent.self] {
                opacityComp.opacity = opacity
                sky.components.set(opacityComp)
            } else {
                sky.components.set(OpacityComponent(opacity: opacity))
            }
            
            sky.isEnabled = opacity > 0.001
        }
        
        // 2. BLEND LIGHTING
        // Sun intensity drops during storms
        let baseSunIntensity: Float = weather == .stormy ? 800 : 6000
        
        if let sun = sunLight {
            sun.light.intensity = simd_mix(sun.light.intensity, baseSunIntensity, 0.01)
            let dayColor = currentEnvironment.ambientColorDay
            let stormColor = currentEnvironment.ambientColorStorm
            sun.light.color = lerpColor(dayColor, stormColor, t: CGFloat(weatherTransition))
        }
    }
    
    private func lerpColor(_ c1: UIColor, _ c2: UIColor, t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        c1.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        c2.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t,
                       green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t,
                       alpha: a1 + (a2 - a1) * t)
    }
    
    private func setupEnvironment() {
        let seed = Int32(creatureModel?.worldSeed ?? 42)
        
        // 1. Initialize deterministic generators bound to this creature
        self.noiseSource = GKPerlinNoiseSource(frequency: 0.1, octaveCount: 3, persistence: 0.5, lacunarity: 2.0, seed: seed)
        self.noise = GKNoise(self.noiseSource)
        self.randomSource = GKMersenneTwisterRandomSource(seed: UInt64(seed))
        
        let baseSize: Float = 800.0
        let baseDepth: Float = 30.0 // Increased from 10.0 to 30.0 to safely clear -15.0m valleys!
        
        // 2. CONTOURED EARTH FOUNDATION (Mirroring the hills)
        let baseMesh = generateDirtFoundation(width: baseSize, depth: baseSize, segments: 100, baseDepth: baseDepth)
        var baseMat = PhysicallyBasedMaterial()
        if let tex = dirtTexture {
            baseMat.baseColor = .init(tint: .white, texture: .init(tex))
        } else {
            baseMat.baseColor = .init(tint: .init(red: 0.3, green: 0.2, blue: 0.1, alpha: 1.0))
        }
        baseMat.roughness = 0.9
        let baseEntity = ModelEntity(mesh: baseMesh, materials: [baseMat])
        self.dirtBaseEntity = baseEntity
        
        // 2. SURFACE HILLS (Grass)
        let groundEntity = generateHillMesh(width: baseSize, depth: baseSize, segments: 100)
        var groundMat = PhysicallyBasedMaterial()
        // Use a dynamic elevation texture to create sand below -12m
        groundMat.baseColor = .init(tint: .white, texture: .init(generateElevationTexture()))
        groundMat.roughness = 1.0 
        groundMat.specular = .init(floatLiteral: 0.0) // No shiny highlights on grass
        groundMat.clearcoat = 0.0
        groundEntity.model?.materials = [groundMat]
        
        let anchor = AnchorEntity(world: .zero)
        
        // 3. GRID-BASED GRASS SYSTEM (Distance Culling Enabled)
        // Divide into an 8x8 grid of 50m patches (400x400m area)
        let gridSize = 8
        let patchSize: Float = 50.0
        let bladesPerPatch = 50_000 // BUMPED UP! Total: ~3.2 million blades!
        
        for gridX in 0..<gridSize {
            for gridZ in 0..<gridSize {
                let centerX = Float(gridX) * patchSize - (Float(gridSize) * patchSize / 2.0) + (patchSize / 2.0)
                let centerZ = Float(gridZ) * patchSize - (Float(gridSize) * patchSize / 2.0) + (patchSize / 2.0)
                
                if let grassPatch = generateGridGrassPatch(count: bladesPerPatch, size: patchSize, centerX: centerX, centerZ: centerZ) {
                    grassPatch.position = [centerX, 0, centerZ]
                    anchor.addChild(grassPatch)
                    self.grassPatches.append(grassPatch)
                }
            }
        }
        
        // 4. WATER BODIES (Lowest 5% only)
        // Height range is roughly -15 to 15 (30m total). 5% of 30m is 1.5m.
        // Base is -15, so water at -13.5m.
        setupWater(anchor: anchor, level: -13.5)
        anchor.addChild(baseEntity)
        anchor.addChild(groundEntity)
        arView.scene.addAnchor(anchor)
        self.groundEntity = groundEntity
        
        // Add Invisible Collision Walls
        addBoundaryWalls(size: baseSize)
        
        // LIGHTING RIG
        setupLighting()
        
        // SETUP CAMERA RIG
        camera.camera.fieldOfViewInDegrees = 60
        camera.position = [0, 5, 12]
        camera.look(at: .zero, from: [0, 5, 12], relativeTo: nil)
        
        cameraPivot.addChild(camera)
        let camAnchor = AnchorEntity(world: .zero)
        camAnchor.addChild(cameraPivot)
        arView.scene.addAnchor(camAnchor)
    }
    
    private func setupLighting() {
        // SUN LIGHT (Shadows enabled) - Dimmed from 6000
        let sun = DirectionalLight()
        sun.light.intensity = 3500
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 80, depthBias: 1.0)
        let sunAnchor = AnchorEntity(world: [15, 25, 15])
        sunAnchor.look(at: .zero, from: [15, 25, 15], relativeTo: nil)
        sunAnchor.addChild(sun)
        arView.scene.addAnchor(sunAnchor)
        self.sunLight = sun
        
        // FILL LIGHT - Dimmed from 1500
        let fillLight = PointLight()
        fillLight.light.intensity = 800
        let fillAnchor = AnchorEntity(world: [0, 20, 0])
        fillAnchor.addChild(fillLight)
        arView.scene.addAnchor(fillAnchor)
        
        // RIM LIGHT
        let rimLight = DirectionalLight()
        rimLight.light.intensity = 2000
        rimLight.light.color = .init(white: 0.9, alpha: 1.0)
        let rimAnchor = AnchorEntity(world: [-15, 20, -15])
        rimAnchor.look(at: .zero, from: [-15, 20, -15], relativeTo: nil)
        rimAnchor.addChild(rimLight)
        arView.scene.addAnchor(rimAnchor)
        
        // LIGHTNING LIGHT (Normally off)
        let lightning = DirectionalLight()
        lightning.light.intensity = 0
        lightning.light.color = .init(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
        let lightningAnchor = AnchorEntity(world: [0, 30, 0])
        lightningAnchor.look(at: .zero, from: [0, 30, 0], relativeTo: nil)
        lightningAnchor.addChild(lightning)
        arView.scene.addAnchor(lightningAnchor)
        self.lightningLight = lightning
    }
    
    private func startEnvironmentalSimulation() {
        // Lower logical update rates for better performance (60Hz -> 30Hz)
        // WIND-DRIVEN CLOUD DRIFT
        Timer.publish(every: 1/10, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.driftClouds()
        }.store(in: &cancellables)
        
        Timer.publish(every: 1/30, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.updateWind()
            self?.updateFireflies()
            self?.updateWaterAndFish()
        }.store(in: &cancellables)
        
        Timer.publish(every: 60.0, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.cycleWeather()
        }.store(in: &cancellables)
        
        // AI & Logic Update (Throttled to 40Hz; interpolation handles visual smoothness)
        Timer.publish(every: 1/40, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.updateAI()
        }.store(in: &cancellables)
    }
    
    private func cycleWeather() {
        let roll = Double.random(in: 0...1)
        if roll > 0.9 {
            self.weather = .stormy
            self.startRain()
            self.seekShelter()
        } else {
            self.weather = .sunny
            self.stopRain()
        }
        updateSkyboxForWeather()
    }
    
    private func generateHighFidelityWorld() {
        // CLEAN SLATE WORLD GENERATION
        let natureAnchor = AnchorEntity(world: .zero)
        self.natureEntities = []
        var spawnPoints: [SIMD3<Float>] = []
        
        // Reserve the Umbrella's "Home" spot so trees don't spawn on top of it!
        let umbrellaHome = SIMD3<Float>(-6.0, 0, 6.0)
        spawnPoints.append(umbrellaHome)
        
        // 1. Optimized High-Quality Forest (100 trees)
        for _ in 0..<100 {
            let x = randomFloat(in: -380...380)
            let z = randomFloat(in: -380...380)
            let pos = SIMD3<Float>(x, 0, z)
            let h = getTerrainHeight(at: pos)
            
            // 6.0m spacing to ensure performance with high-quality models
            if length(pos) < 5.0 { continue }
            if h < -10.0 { continue }
            if spawnPoints.contains(where: { length($0 - pos) < 6.0 }) { continue }
            
            spawnPoints.append(pos)
            
            let tree = createProceduralTree()
            tree.name = "Tree_\(self.natureEntities.count + 1)"
            tree.position = [x, h, z]
            tree.orientation = simd_quatf(angle: randomFloat(in: 0...(2 * .pi)), axis: [0, 1, 0])
            tree.scale = [1, 1, 1] * randomFloat(in: 0.9...1.3)
            natureAnchor.addChild(tree)
            self.natureEntities.append(tree)
            self.horizontalObstacles.append(tree)
        }
        
        // No fish, back to basics
        if Self.enableUSDZFish && fishTemplates.isEmpty == false {
            for _ in 0..<30 {
                let x = randomFloat(in: -380...380)
                let z = randomFloat(in: -380...380)
                let h = getTerrainHeight(at: [x, 0, z])
                if h < -14.0 { // Deep water
                    let fish = fishTemplates.randomElement()!.clone(recursive: true)
                    let depth = randomFloat(in: -13.0 ... -11.0)
                    fish.position = [x, depth, z]
                    
                    // Fix orientation: many USDZ fish face "Down" or "Up" by default
                    let pitchFix = simd_quatf(angle: .pi/2, axis: [1, 0, 0])
                    fish.orientation = pitchFix
                    
                    fish.scale *= randomFloat(in: 0.8...1.5)
                    natureAnchor.addChild(fish)
                    activeFishEntities.append((entity: fish, speed: randomFloat(in: 0.01...0.03), center: fish.position))
                }
            }
        }
        
        // 2. Strategic Rock Placement (20 clusters)
        for _ in 0..<20 {
            let x = randomFloat(in: -380...380)
            let z = randomFloat(in: -380...380)
            let pos = SIMD3<Float>(x, 0, z)
            let h = getTerrainHeight(at: pos)
            
            // avoid water/sand
            if length(pos) < 3.0 { continue }
            if h < -10.0 { continue }
            if spawnPoints.contains(where: { length($0 - pos) < 4.5 }) { continue }
            
            spawnPoints.append(pos)
            let rock = createProceduralRock()
            rock.name = "Rock_\(self.natureEntities.count + 1)"
            rock.position = [x, h - 0.1, z]
            natureAnchor.addChild(rock)
            // DO NOT add rocks to natureEntities anymore - Bubbles should walk over/through them horizontally
        }
        
        // Spawn 3D volumetric clouds
        createClouds(anchor: natureAnchor)
        
        createFireflies(anchor: natureAnchor)
        
        // Umbrella remains at constant "Home" spot
        let umbrella = createBeachUmbrella()
        umbrella.name = "Umbrella"
        let uh = getTerrainHeight(at: [-6.0, 0, 6.0])
        umbrella.position = [-6.0, uh, 6.0]
        natureAnchor.addChild(umbrella)
        self.shelterEntity = umbrella
        self.horizontalObstacles.append(umbrella)
        arView.scene.addAnchor(natureAnchor)
    }
    
    private func createProceduralTree() -> Entity {
        let root = Entity()
        
        // ── SIMPLIFIED CURVED TRUNK ───────────────────────────────────────────────────────
        // Reduced from 4 segments to 2 for 50% entity savings
        let segments = 2
        let segmentHeight: Float = randomFloat(in: 3.0...4.0) / Float(segments)
        let trunkRadius: Float = randomFloat(in: 0.22...0.32)
        let leanAngle = randomFloat(in: -0.12...0.12)
        
        var barkMat = PhysicallyBasedMaterial()
        barkMat.baseColor = .init(tint: UIColor(red: 0.45, green: 0.35, blue: 0.25, alpha: 1.0))
        barkMat.roughness = 0.95
        
        var lastPivot = root
        for i in 0..<segments {
            let mesh = MeshResource.generateCylinder(height: segmentHeight, radius: trunkRadius * (1.0 - Float(i)*0.1))
            let segment = ModelEntity(mesh: mesh, materials: [barkMat])
            segment.position.y = segmentHeight / 2
            
            let pivot = Entity()
            pivot.position.y = i == 0 ? 0 : segmentHeight
            pivot.orientation = simd_quatf(angle: leanAngle, axis: [1, 0, 1])
            pivot.addChild(segment)
            
            lastPivot.addChild(pivot)
            lastPivot = pivot
        }
        
        // ── OPTIMIZED FRONDS ─────────────────────────────────────
        // Reduced layers and fronds per layer for massive entity savings (148 -> 26 entities per tree)
        let layers = 2
        let frondsPerLayer = 6
        
        for layer in 0..<layers {
            let layerHeightOffset = Float(layer) * 0.5
            
            for i in 0..<frondsPerLayer {
                let frondBasePivot = Entity()
                frondBasePivot.position.y = segmentHeight + layerHeightOffset
                
                let rotation = simd_quatf(angle: (Float(i) / Float(frondsPerLayer)) * .pi * 2 + (Float(layer) * 0.4), axis: [0, 1, 0])
                let startUp = simd_quatf(angle: -0.14, axis: [1, 0, 0]) 
                frondBasePivot.orientation = rotation * startUp
                
                let leafLength = randomFloat(in: 4.5...6.0) * (1.1 - Float(layer) * 0.1)
                
                // Use a single ModelEntity for the entire frond instead of 3 segments
                let mesh = MeshResource.generateBox(size: [1.2, 0.015, leafLength])
                var mat = PhysicallyBasedMaterial()
                let greenHue = 0.6 + Float(layer) * 0.1
                mat.baseColor = .init(tint: UIColor(red: 0.02, green: CGFloat(greenHue), blue: 0.1, alpha: 1.0))
                mat.roughness = 0.7
                
                let frond = ModelEntity(mesh: mesh, materials: [mat])
                frond.position.z = leafLength / 2.0
                frondBasePivot.addChild(frond)
                
                lastPivot.addChild(frondBasePivot)
            }
        }
        
        return root
    }
    
    private func createProceduralRock() -> Entity {
        let root = Entity()
        let clusterSize = Int(randomFloat(in: 3...5))
        let baseRockSize = randomFloat(in: 0.5...1.0)
        
        var rockMat = PhysicallyBasedMaterial()
        if let tex = rockTexture {
            rockMat.baseColor = .init(texture: .init(tex))
        } else {
            rockMat.baseColor = .init(tint: .gray)
        }
        rockMat.roughness = 1.0
        rockMat.metallic = 0.0
        rockMat.clearcoat = 0.0
        
        let filter = CollisionFilter(group: groundGroup, mask: itemGroup) // Treated like floor now
        
        for _ in 0..<clusterSize {
            let sX = baseRockSize * randomFloat(in: 0.6...1.2)
            let sY = baseRockSize * randomFloat(in: 0.4...0.8)
            let sZ = baseRockSize * randomFloat(in: 0.6...1.2)
            
            let mesh = MeshResource.generateBox(size: [sX, sY, sZ])
            let subRock = ModelEntity(mesh: mesh, materials: [rockMat])
            
            // Random jitter and rotation
            let jitterX = randomFloat(in: -0.2...0.2)
            let jitterZ = randomFloat(in: -0.2...0.2)
            subRock.position = [jitterX, sY/2 - 0.1, jitterZ]
            subRock.orientation = simd_quatf(angle: randomFloat(in: 0...(2 * .pi)), axis: [0, 1, 0]) *
            simd_quatf(angle: randomFloat(in: -0.2...0.2), axis: [1, 0, 0])
            
            // Add to collision directly so it inherits the exact rotation and orientation of the rock model.
            let shape = ShapeResource.generateBox(width: sX * 0.85, height: sY * 0.85, depth: sZ * 0.85)
            subRock.components.set(CollisionComponent(shapes: [shape], filter: filter))
            subRock.components.set(PhysicsBodyComponent(mode: .static))
            subRock.name = "Rock_Face"
            
            root.addChild(subRock)
        }
        return root
    }
    
    private func createBeachUmbrella() -> Entity {
        let root = Entity()
        
        var poleMat = PhysicallyBasedMaterial()
        poleMat.baseColor = .init(tint: .init(white: 0.9, alpha: 1.0))
        poleMat.metallic = 1.0
        poleMat.roughness = 0.1
        
        // 1. Thin Pole (Use Box instead of Cylinder for iOS 17 compatibility) - Enlarged by 1.5x
        let poleMesh = MeshResource.generateBox(size: [0.12, 3.75, 0.12])
        let pole = ModelEntity(mesh: poleMesh, materials: [poleMat])
        pole.position = [0, 1.875, 0]
        pole.name = "Umbrella_Pole"
        root.addChild(pole)
        
        // 2. Umbrella Top (Procedural Concave Shell)
        let domeMesh = generateConcaveUmbrellaMesh(radius: 2.25, height: 0.8)
        var fabricMat = PhysicallyBasedMaterial()
        if let tex = umbrellaTexture {
            fabricMat.baseColor = .init(tint: .white, texture: .init(tex))
        } else {
            fabricMat.baseColor = .init(tint: .init(red: 0, green: 0.6, blue: 1.0, alpha: 1.0))
        }
        fabricMat.roughness = 0.7
        fabricMat.faceCulling = PhysicallyBasedMaterial.FaceCulling.none // See the underside!
        
        let dome = ModelEntity(mesh: domeMesh, materials: [fabricMat])
        dome.position = [0, 3.75, 0] 
        root.addChild(dome)
        
        // 3. Optional Shade Light (Warm glow under umbrella)
        let light = PointLight()
        light.light.intensity = 750
        light.light.color = .orange
        light.position = [0, 3.0, 0]
        root.addChild(light)
        
        // Static Collision (Pole only, to prevent the creature getting stuck on the roof)
        let filter = CollisionFilter(group: environmentGroup, mask: creatureGroup.union(itemGroup))
        root.components.set(CollisionComponent(shapes: [.generateBox(width: 0.15, height: 3.75, depth: 0.15).offsetBy(translation: [0, 1.875, 0])], filter: filter))
        root.components.set(PhysicsBodyComponent(mode: .static))
        
        return root
    }
    
    private func generateConcaveUmbrellaMesh(radius: Float, height: Float) -> MeshResource {
        var descriptor = MeshDescriptor(name: "umbrella")
        let segments = 32
        let rings = 8
        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        
        for r in 0...rings {
            let phi = (Float(r) / Float(rings)) * (.pi / 2.0) // 0 to 90 degrees
            let ringY = (1.0 - cos(phi)) * height // 0 at top, height at bottom
            let ringRadius = sin(phi) * radius
            
            for s in 0...segments {
                let theta = (Float(s) / Float(segments)) * (2 * .pi)
                positions.append([cos(theta) * ringRadius, height - ringY, sin(theta) * ringRadius])
                uvs.append([0.5 + 0.5 * sin(phi) * cos(theta), 0.5 + 0.5 * sin(phi) * sin(theta)])
            }
        }
        
        // Face generation for rings
        for r in 0..<rings {
            for s in 0..<segments {
                let current = UInt32(r * (segments + 1) + s)
                let next = current + 1
                let below = current + UInt32(segments + 1)
                let belowNext = below + 1
                
                indices.append(contentsOf: [current, below, next])
                indices.append(contentsOf: [next, below, belowNext])
            }
        }
        
        descriptor.positions = MeshBuffer(positions)
        descriptor.textureCoordinates = MeshBuffer(uvs)
        descriptor.primitives = .triangles(indices)
        
        return try! MeshResource.generate(from: [descriptor])
    }
    
    // MARK: - 3D CLOUD SYSTEM
    private func createClouds(anchor: AnchorEntity) {
        // 20 volumetric cloud clusters floating at altitude 150-250m
        for _ in 0..<20 {
            let cloud = Entity()
            
            // Each cloud is a cluster of overlapping ellipsoids
            let clusterSize = Int.random(in: 4...8)
            for _ in 0..<clusterSize {
                let rx = Float.random(in: 12...35)
                let ry = Float.random(in: 5...12)
                let rz = Float.random(in: 10...28)
                let puff = ModelEntity(
                    mesh: .generateSphere(radius: 1.0),
                    materials: [makeCloudMaterial()]
                )
                puff.scale = [rx, ry, rz]
                puff.position = [
                    Float.random(in: -20...20),
                    Float.random(in: -3...3),
                    Float.random(in: -15...15)
                ]
                cloud.addChild(puff)
            }
            
            // Random altitude and radius from center
            let radius = Float.random(in: 50...350)
            let angle = Float.random(in: 0...(2 * .pi))
            let altitude = Float.random(in: 150...280)
            cloud.position = [cos(angle) * radius, altitude, sin(angle) * radius]
            
            anchor.addChild(cloud)
            
            let driftSpeed = Float.random(in: 0.008...0.025) // slow drift
            let driftAngle = Float.random(in: 0...(2 * .pi))
            cloudEntities.append((entity: cloud, speed: driftSpeed, angle: driftAngle))
        }
    }
    
    private func makeCloudMaterial() -> UnlitMaterial {
        var mat = UnlitMaterial()
        let brightness = Float.random(in: 0.88...1.0)
        let opacity = Float.random(in: 0.55...0.80)
        mat.color = .init(tint: UIColor(
            red: CGFloat(brightness),
            green: CGFloat(brightness),
            blue: CGFloat(min(brightness + 0.02, 1.0)),
            alpha: CGFloat(opacity)
        ))
        return mat
    }
    
    private func driftClouds() {
        for i in cloudEntities.indices {
            var entry = cloudEntities[i]
            // Move cloud in its drift direction
            let dx = cos(entry.angle) * entry.speed
            let dz = sin(entry.angle) * entry.speed
            entry.entity.position.x += dx
            entry.entity.position.z += dz
            
            // Wrap around if drifted too far (1000m boundary)
            let dist = length(SIMD2<Float>(entry.entity.position.x, entry.entity.position.z))
            if dist > 500 {
                entry.entity.position.x = -entry.entity.position.x * 0.8
                entry.entity.position.z = -entry.entity.position.z * 0.8
            }
            cloudEntities[i] = entry
        }
    }
    
    private func updateWaterAndFish() {
        // Water Bobbing / Waves
        wavePhase += 0.05
        if let water = waterEntity {
            water.position.y = -10.5 + sin(wavePhase) * 0.15
        }
        
        // Fish Swimming
        if Self.enableUSDZFish {
            for i in activeFishEntities.indices {
                let entry = activeFishEntities[i]
                let time = wavePhase * entry.speed * 20.0
                let radius: Float = 10.0
                let newX = entry.center.x + cos(time) * radius
                let newZ = entry.center.z + sin(time) * radius
                entry.entity.position = [newX, entry.entity.position.y, newZ]
                // Point the fish in the direction of movement
                let dx = -sin(time)
                let dz = cos(time)
                entry.entity.orientation = simd_quatf(angle: atan2(dx, dz), axis: [0, 1, 0])
            }
        }
    }
    
    private func createFireflies(anchor: AnchorEntity) {
        let mesh = MeshResource.generateSphere(radius: 0.03)
        var mat = UnlitMaterial()
        mat.color = .init(tint: UIColor(red: 0.8, green: 1.0, blue: 0.5, alpha: 1.0))
        
        // Reduced from 200 to 20 for 90% efficiency gain
        for _ in 0..<20 {
            let firefly = ModelEntity(mesh: mesh, materials: [mat])
            let x = randomFloat(in: -100...100)
            let z = randomFloat(in: -100...100)
            let h = getTerrainHeight(at: [x, 0, z])
            firefly.position = [x, h + randomFloat(in: 1.0...3.0), z]
            
            anchor.addChild(firefly)
            fireflyEntities.append(firefly)
        }
    }
    
    private func updateFireflies() {
        let time = Float(Date().timeIntervalSince1970)
        for (i, firefly) in fireflyEntities.enumerated() {
            let offset = Float(i)
            firefly.position.y += sin(time * 2.0 + offset) * 0.005
            firefly.position.x += cos(time * 1.5 + offset) * 0.005
        }
    }
    
    private func startRain() {
        guard rainEntities.isEmpty else { return }
        let rainAnchor = AnchorEntity(world: .zero)
        rainAnchor.name = "rainRoot"
        
        let rainMesh = MeshResource.generateBox(size: [0.008, 0.25, 0.008])
        var rainMat = UnlitMaterial()
        rainMat.color = .init(tint: .white.withAlphaComponent(0.4))
        
        // Reduced from 2000 to 200 for 90% efficiency gain
        for _ in 0..<200 {
            let drop = ModelEntity(mesh: rainMesh, materials: [rainMat])
            drop.position = [Float.random(in: -100...100), Float.random(in: 0...20), Float.random(in: -100...100)]
            rainAnchor.addChild(drop)
            rainEntities.append(drop)
        }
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
            if drop.position.y < 0 { drop.position.y = 20 }
        }
    }
    
    func addCreature(_ creature: Creature) {
        self.creatureModel = creature
        arView.scene.anchors.first(where: { $0.name == "creatureAnchor" })?.removeFromParent()
        let creatureAnchor = AnchorEntity(world: .zero)
        creatureAnchor.name = "creatureAnchor"
        
        // 1. Gummy Material Construction
        var bodyMat = PhysicallyBasedMaterial()
        
        // Procedural Gummy Texture (Tri-Color Support)
        let initialColors = getPaletteForMood()
        if let gummyTexture = generateGummyTextureResource(colors: initialColors) {
            bodyMat.baseColor = .init(texture: .init(gummyTexture))
            bodyMat.emissiveColor = .init(texture: .init(gummyTexture))
            bodyMat.emissiveIntensity = 0.25 // Inner Glow for visibility
        }
        
        bodyMat.roughness = 0.05
        bodyMat.metallic = 0.0
        bodyMat.clearcoat = 1.0
        bodyMat.clearcoatRoughness = 0.0
        
        let bodyMesh = MeshResource.generateSphere(radius: 0.8)
        let body = ModelEntity(mesh: bodyMesh, materials: [bodyMat])
        
        // CREATURE FILTER: Collide with trees/environment and items
        let collisionFilter = CollisionFilter(group: creatureGroup, mask: environmentGroup.union(itemGroup))
        body.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.8)], filter: collisionFilter))
        
        // Kinematic body: lets the physics engine push the ball on contact,
        // while we still drive position manually each tick.
        body.components.set(PhysicsBodyComponent(massProperties: .init(mass: 60.0),
                                                 material: .generate(friction: 0.8, restitution: 0.0),
                                                 mode: .kinematic))
        
        body.scale = [1.0, 0.85, 1.0] // Soft, squished base
        body.position.y = 0.9 // Lowered COM to ground the feet firmly
        body.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) // Flip 180 to align face correctly with forward motion
        
        creatureAnchor.addChild(body)
        
        // 2. SHARED MATERIAL PROPS
        self.creatureBodyMaterial = bodyMat // Save for limb reuse
        
        // 3. Stubby Protrusions (Limbs)
        addLimbsToCreature(body)
        
        // 4. GROUND GLOW (Diagnostic Status)
        let glow = PointLight()
        glow.light.intensity = 5000
        glow.light.color = .init(red: 0.5, green: 0.7, blue: 1.0, alpha: 1.0)
        glow.position = [0, -0.4, 0]
        body.addChild(glow)
        self.creatureGlow = glow
        
        // 5. Add Face and Finish
        addFaceToCreature(body)
        arView.scene.addAnchor(creatureAnchor)
        self.creatureEntity = creatureAnchor // Store anchor for world movement
        
        // 5. Start Behavioral Cycles
        pickNewAITarget()
    }
    
    private func addLimbsToCreature(_ body: Entity) {
        self.limbs.removeAll()
        guard let bodyMat = self.creatureBodyMaterial else { return }
        
        // Organic sphere nubs (Continuous gel mass look)
        let limbMesh = MeshResource.generateSphere(radius: 0.25)
        
        let positions: [SIMD3<Float>] = [
            [-0.35, -0.65, 0.3], [0.35, -0.65, 0.3],
            [-0.3, -0.65, -0.4], [0.3, -0.65, -0.4]
        ]
        
        for pos in positions {
            let limb = ModelEntity(mesh: limbMesh, materials: [bodyMat])
            limb.position = pos
            body.addChild(limb)
            self.limbs.append(limb)
        }
    }
    
    // HELPER: Anti-NaN vector normalization
    private func safeNormalize(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let len = length(v)
        if len > 0.0001 && !len.isNaN {
            return v / len
        }
        return .zero
    }
    
    private func updateAI() {
        guard let creature = creatureEntity else { return }
        
        // CAMERA FOLLOW/GUARD LOGIC
        if cameraMode == .follow {
            // Snappier centering
            cameraPivot.position = simd.mix(cameraPivot.position, creature.position, t: 0.12)
            
            // FOCUS LOCK: Adjust target height based on zoom (Lowered for intimate macro focus)
            let zoomDist = camera.position.z
            let progress = max(0, min(1, zoomDist / 10.0))
            let targetHeight = Float(simd_mix(0.15, 0.45, Double(progress)))
            let focusPoint = creature.position + [0, targetHeight, 0]
            camera.look(at: focusPoint, from: camera.position(relativeTo: nil), relativeTo: nil)
        }
        
        // Ensure Camera Pivot and LENS never sink below terrain (Worm's-eye limit)
        let camPivotTerrainH = getTerrainHeight(at: cameraPivot.position)
        cameraPivot.position.y = max(cameraPivot.position.y, camPivotTerrainH + 0.01)
        
        // HARD COLLISION: Check the camera lens world position
        let camWorldPos = camera.position(relativeTo: nil)
        let camTerrainH = getTerrainHeight(at: camWorldPos)
        if camWorldPos.y < camTerrainH + 0.2 {
            // Push pivot up until camera clears terrain
            cameraPivot.position.y += (camTerrainH + 0.2 - camWorldPos.y)
        }
        
        // Walk speed — fast enough to look purposeful, slow enough to look organic
        let baseSpeed: Float = Float(currentNeeds.energy * 0.04 + 0.02)
        
        // If playing, update target to ball's current location
        if isChasingBall, let ball = ballEntity {
            targetPosition = ball.position
        }
        if let target = targetPosition {
            let currentPos = creature.position
            // Use 2D distance for arrival check so Bubbles doesn't get stuck walking 
            // when his height (on hills) prevents him from hitting a 3D target coordinate exactly
            let distToTarget = length((target - currentPos) * [1, 0, 1])
            
            if distToTarget > 0.4 {
                isWalking = true
                isWaitingForNextTarget = false
                var desiredDir = safeNormalize(target - currentPos)
                
                // SPHERICAL PROBE ENGINE
                let probeDist: Float = 2.4 // Increased range for better reaction
                let rayStart = currentPos + [0, 1.1, 0] // 1.1m (Head Level)
                let rayEnd = rayStart + desiredDir * probeDist
                
                let hits = arView.scene.raycast(from: rayStart, to: rayEnd, query: .any, mask: environmentGroup, relativeTo: nil)
                
                var currentSpeed = baseSpeed
                if let hit = hits.first {
                    // SLIDE PHYSICS: Reflect velocity across the collision normal
                    let hitNormal = hit.normal
                    let reflected = desiredDir - 2 * dot(desiredDir, hitNormal) * hitNormal
                    desiredDir = safeNormalize(reflected + (hitNormal * 0.5)) // Bias slightly away from the wall
                    currentSpeed *= 0.5 // Slow down inside obstacles
                    creatureGlow?.light.color = .orange
                } else {
                    creatureGlow?.light.color = .init(red: 0.6, green: 0.75, blue: 1.0, alpha: 1.0)
                    debugStatus = "" 
                }
                
                // BOUNDARY REPULSION (Keep on the map)
                let dCenter = length(currentPos * [1, 0, 1])
                if dCenter > 320.0 {
                    let toCenter = safeNormalize(SIMD3<Float>(-currentPos.x, 0, -currentPos.z))
                    desiredDir = safeNormalize(desiredDir + (toCenter * (dCenter - 320.0)))
                }
                
                // Apply Smoothed Velocity
                let targetVel = desiredDir * currentSpeed
                locomotionVelocity = simd_mix(locomotionVelocity, targetVel, SIMD3<Float>(repeating: 0.15))
                
                creature.position += locomotionVelocity
                let th = getTerrainHeight(at: creature.position)
                let waterLevel: Float = -9.5
                // Lift the creature 0.45m so they stand 'on' the terrain, or let them swim half-submerged on the water!
                let surfaceY = max(th, waterLevel) // Root sits on ground or water surface
                let mixFactor: Float = (th > waterLevel - 0.1) ? 0.95 : 0.15 // Snap fast on land, smooth on water
                creature.position.y = simd_mix(creature.position.y, surfaceY, mixFactor) 
                
                // ENERGY DECAY: Only when active (Walking or Playing)
                let locomotionMag = length(locomotionVelocity)
                if locomotionMag > 0.05 || isChasingBall {
                    let activityMultiplier: Float = isChasingBall ? 3.0 : 1.0
                    let decayPerSec = Float(1.0 / Creature.energyLifespan)
                    // Adjusted for 40Hz logic rate
                    currentNeeds.energy = max(0.0, currentNeeds.energy - Double(decayPerSec * (1.0/40.0) * activityMultiplier))
                }
                
                // THOUGHT CYCLING
                updateThoughts()
                
                // 3. MANUAL BILLBOARD FOR SPEECH BUBBLES (iOS 17 Compatibility)
                if let bubble = speechBubbleEntity {
                    bubble.look(at: camera.position(relativeTo: nil), from: bubble.position(relativeTo: nil), relativeTo: nil)
                    // Flip 180 on Y because standard 'lookAt' points the back of the text at the camera
                    bubble.orientation = bubble.orientation * simd_quatf(angle: .pi, axis: [0, 1, 0])
                }
                
                // WEATHER & ENVIRONMENT TRANSITIONS
                updateEnvironmentTransitions()
                
                // DISTANCE CULLING FOR GRASS & TREES
                // Only render grass chunks and trees within view/proximity to save thousands of draw calls
                let camPos = cameraPivot.position
                for patch in grassPatches {
                    let dist = length(patch.position - camPos)
                    patch.isEnabled = dist < 120.0
                }
                
                for tree in natureEntities {
                    let dist = length(tree.position - camPos)
                    tree.isEnabled = dist < 200.0
                }
                
                // PUSH-APART: Prevent Bubbles from overlapping whitelist obstacles
                for obstacle in horizontalObstacles {
                    // Performance: Proximity check before expensive math
                    if length(obstacle.position - creature.position) > 5.0 { continue }
                    
                    let obstaclePos2D = SIMD3<Float>(obstacle.position.x, 0, obstacle.position.z)
                    let creaturePos2D = SIMD3<Float>(creature.position.x, 0, creature.position.z)
                    let toCreature = creaturePos2D - obstaclePos2D
                    let dist = length(toCreature)
                    let minSep: Float = 1.3 // trunk radius(0.45/2) + creature radius(0.8) + margin
                    if dist > 0.001 && dist < minSep {
                        creatureGlow?.light.color = .red // Flash red on hard collision
                        
                        let push = normalize(toCreature) * (minSep - dist)
                        creature.position.x += push.x
                        creature.position.z += push.z
                        
                        // If we are hard-colliding, we might be stuck
                        stuckFrames += 1
                        
                        // Also bleed off velocity in push direction to stop oscillation
                        let vDot = dot(locomotionVelocity, normalize(toCreature))
                        if vDot < 0 {
                            locomotionVelocity -= normalize(toCreature) * vDot * 0.9
                        }
                    }
                }
                
                // STUCK RECOVERY
                let distMoved = length(creature.position - lastPosition)
                if distMoved < 0.005 && locomotionMag > 0.1 {
                    stuckFrames += 1
                } else {
                    stuckFrames = max(0, stuckFrames - 2)
                }
                lastPosition = creature.position
                
                if stuckFrames > 40 {
                    // We are stuck! Perform a nudge and change plans
                    let nudgeX = Float.random(in: -0.5...0.5)
                    let nudgeZ = Float.random(in: -0.5...0.5)
                    let nudge = SIMD3<Float>(nudgeX, 0, nudgeZ)
                    creature.position += nudge
                    pickNewAITarget()
                    stuckFrames = 0
                    print("🚧 \(creatureModel?.name ?? "The creature") was stuck! Nudged and replanned.")
                }
                
                // Facing logic (Smoothly interpolate the angle)
                if length(locomotionVelocity) > 0.05 && !isSleeping {
                    let targetAngle = atan2(locomotionVelocity.x, locomotionVelocity.z)
                    // Shortest path interpolation for angles
                    var diff = targetAngle - currentFacingAngle
                    while diff > .pi { diff -= 2 * .pi }
                    while diff < -.pi { diff += 2 * .pi }
                    currentFacingAngle += diff * 0.12
                }
                
                animateWaddle(creature, isMoving: true)
                
                // BALL INTERACTION & BOUNDARY GUARD
                if let ball = ballEntity {
                    let ballDist = length(creature.position - ball.position)
                    
                    // 1. Kick Logic — radius is creature(0.8) + ball(0.5) = 1.3m contact distance
                    if ballDist < 1.35 {
                        let kickDir = safeNormalize(ball.position - creature.position)
                        // Heavier kick with a bit of "pop" (upward lift)
                        let impulse = (kickDir * 6.0) + SIMD3<Float>(0, 2.0, 0)
                        ball.applyLinearImpulse(impulse, relativeTo: nil)
                        updateFacialExpression(.happy)
                        
                        if Float.random(in: 0...1) > 0.7 {
                            isChasingBall = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                self.updateFacialExpression(.idle)
                            }
                        }
                    } else if ballDist < 2.5 {
                        updateFacialExpression(.determined)
                    }
                    
                    // 2. Boundary Constrain
                    let ballDistFromCenter = length(ball.position * [1, 0, 1])
                    if ballDistFromCenter > 364.0 {
                        let toCenter = safeNormalize(-ball.position * [1, 0, 1])
                        ball.applyLinearImpulse(toCenter * 0.4, relativeTo: nil)
                        ball.position.x = simd_clamp(ball.position.x, -370.0, 370.0)
                        ball.position.z = simd_clamp(ball.position.z, -370.0, 370.0)
                        
                        // Failsafe: if it tunnels out of bounds
                        if ballDistFromCenter > 400.0 { ball.position = [0, 5, 0] }
                    }
                    
                    // 3. Absolute Anti-Tunneling Terrain Clamp + Buoyancy
                    let ballTerrainH = getTerrainHeight(at: ball.position)
                    let waterLevel: Float = -9.5
                    
                    if ball.position.y < waterLevel {
                        // Float in water
                        let depth = waterLevel - ball.position.y
                        let buoyancy = SIMD3<Float>(0, depth * 4.0, 0)
                        ball.applyLinearImpulse(buoyancy, relativeTo: nil)
                        
                        // Dampen velocity to simulate water drag (3x lateral friction)
                        if var motion = ball.components[PhysicsMotionComponent.self] {
                            motion.linearVelocity.x *= 0.76
                            motion.linearVelocity.z *= 0.76
                            motion.linearVelocity.y *= 0.92
                            ball.components[PhysicsMotionComponent.self] = motion
                        }
                    } else if ball.position.y < ballTerrainH - 0.25 {
                        ball.position.y = ballTerrainH + 0.5
                        
                        // Neutralize velocity so it doesn't immediately punch back through on next tick
                        if var motion = ball.components[PhysicsMotionComponent.self] {
                            motion.linearVelocity = .zero
                            motion.angularVelocity = .zero
                            ball.components[PhysicsMotionComponent.self] = motion
                        } else {
                            ball.components[PhysicsMotionComponent.self] = PhysicsMotionComponent(linearVelocity: .zero, angularVelocity: .zero)
                        }
                    }
                }
                
                // FOOD CONSUMPTION LOGIC
                if currentObjective == .seekFood {
                    // Check Pellets
                    for pellet in activeFoodPellets {
                        // Increased radius (1.2m) to allow for Bubbles' large radius (0.8m) + pellet (0.12m)
                        if length(creature.position - pellet.position(relativeTo: nil)) < 1.2 {
                            pellet.removeFromParent()
                            activeFoodPellets.removeAll(where: { $0 == pellet })
                            
                            // Replenish needs on actual consumption
                            currentNeeds.hunger = min(1.0, currentNeeds.hunger + 0.25)
                            currentNeeds.happiness = min(1.0, currentNeeds.happiness + 0.08)
                            
                            // Reward points on successful feeding
                            self.creatureModel?.addPoints(25)
                            
                            updateFacialExpression(.happy)
                            pickNewAITarget()
                            break
                        }
                    }
                    
                    // Check Flowers (Fallback)
                    for flower in wildflowerEntities {
                        if length(creature.position - flower.position) < 1.0 {
                            // Munching a flower
                            flower.scale = .zero // Hide it
                            currentNeeds.hunger = min(1.0, currentNeeds.hunger + 0.15)
                            updateFacialExpression(.happy)
                            pickNewAITarget()
                            break
                        }
                    }
                }
                
            } else {
                // Arrived
                isWalking = false
                targetPosition = nil
                
                // EASE-OUT MOVEMENT
                locomotionVelocity = isSleeping ? .zero : simd_mix(locomotionVelocity, .zero, SIMD3<Float>(repeating: 0.08))
                creature.position.x += locomotionVelocity.x
                creature.position.z += locomotionVelocity.z
                
                if isSleeping {
                    updateFacialExpression(.sleepy)
                } else {
                    animateIdle(creature)
                }
                
                // Guard against stacking timers
                if !isWaitingForNextTarget {
                    isWaitingForNextTarget = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 2.0...5.0)) { [weak self] in
                        self?.isWaitingForNextTarget = false
                        self?.pickNewAITarget()
                    }
                }
            }
        } else {
            isWalking = false
            animateIdle(creature)
        }
        
        // MOOD AESTHETIC UPDATE: Interpolate every frame for smoothness
        updateCreatureAesthetics()
        
        // NEEDS DECAY (Every 120 frames = ~1 second)
        cycleFrameCount += 1
        if cycleFrameCount >= 120 {
            cycleFrameCount = 0
            
            // Linear decay tuned to Tamagotchi lifespans
            // Hunger: 1/15h, Energy: 1/20h, Happiness: 1/24h
            currentNeeds.hunger = max(0, currentNeeds.hunger - (1.0 / (15 * 3600)))
            currentNeeds.energy = max(0, currentNeeds.energy - (isSleeping ? -0.005 : (1.0 / (20 * 3600))))
            currentNeeds.happiness = max(0, currentNeeds.happiness - (1.0 / (24 * 3600)))
            
            // Reward points for high happiness streaks
            if currentNeeds.happiness > 0.85 {
                // Passive point gain every second of joy
                // We'll increment this in the model eventually, but for now we track it here
            }
        }
        
        // High happiness jump logic
        if currentNeeds.happiness > 0.85 && isWalking {
            isHappyJumping = true
        } else {
            isHappyJumping = false
        }
        
        // LIGHTNING FLASH LOGIC
        if weather == .stormy {
            // Roll for lightning strike (Approx once every 5-10 seconds)
            if Int.random(in: 0...600) < 2 {
                lightningIntensity = 1.0
            }
        }
        
        if lightningIntensity > 0 {
            // Decay intensity (Flicker effect)
            lightningIntensity -= 0.08
            let flashVal = max(0, lightningIntensity)
            
            // Apply to light rig
            lightningLight?.light.intensity = flashVal * 50000
            
            // Apply to skybox material (emissive glow) - Always flash the Stormy layer
            if let sky = skyStormyEntity {
                var mat = sky.model?.materials.first as? UnlitMaterial ?? UnlitMaterial()
                
                // Brighten tint to simulate cloud flash
                let flashOpacity = weather == .stormy ? 1.0 : weatherTransition
                let tintVal: CGFloat = 0.4 + CGFloat(flashVal) * 0.6
                mat.color = .init(tint: .init(white: tintVal, alpha: CGFloat(flashOpacity)), texture: mat.color.texture)
                sky.model?.materials = [mat]
            }
        } else {
            lightningLight?.light.intensity = 0
        }
    }
    
    private func pickNewAITarget() {
        if isSleeping { return } // No target picking while asleep
        
        // AI Logic: Wander randomly, Seek Shelter, or PLAY
        if weather == .stormy {
            seekShelter()
            updateFacialExpression(.surprised)
            return
        }
        
        if currentNeeds.energy < 0.2 || isSleeping {
            currentObjective = .seekSleep
            updateFacialExpression(.sleepy)
            if let nearest = natureEntities.min(by: { length($0.position - creatureEntity!.position) < length($1.position - creatureEntity!.position) }) {
                targetPosition = nearest.position + [0.8, 0, 0]
            }
            return
        }
        
        // Priority 1: Manually spawned food
        if !activeFoodPellets.isEmpty {
            currentObjective = .seekFood
            if let nearestPellet = activeFoodPellets.min(by: { length($0.position(relativeTo: nil) - creatureEntity!.position) < length($1.position(relativeTo: nil) - creatureEntity!.position) }) {
                targetPosition = nearestPellet.position(relativeTo: nil)
                return
            }
        }
        
        if currentNeeds.hunger < 0.5 {
            currentObjective = .seekFood
            // Fallback: Flowers
            if let nearestFlower = wildflowerEntities.min(by: { length($0.position - creatureEntity!.position) < length($1.position - creatureEntity!.position) }) {
                targetPosition = nearestFlower.position
                return
            }
        }
        
        // Chance to play with the ball
        if let ball = ballEntity, Float.random(in: 0...1) < 0.35 {
            currentObjective = .play
            isChasingBall = true
            targetPosition = ball.position
            updateFacialExpression(.determined)
        } else {
            currentObjective = .wander
            isChasingBall = false
            updateFacialExpression(.idle)
            
            // SMART TARGET PICKING: Stay within 300m radius
            let radius = Float.random(in: 0...300.0)
            let angle = Float.random(in: 0...(2 * .pi))
            targetPosition = [cos(angle) * radius, 0, sin(angle) * radius]
        }
    }
    
    private func animateWaddle(_ creatureRig: Entity, isMoving: Bool) {
        guard let body = creatureRig.children.first else { return }
        
        // Dynamic gait rate: sync footsteps to the actual ground speed
        gaitProgress += length(locomotionVelocity) * 3.5
        
        let terrainH = getTerrainHeight(at: creatureRig.position)
        
        // Body Jello Sway (Tuned for maximum premium weight)
        let sway = sin(gaitProgress) * 0.04
        let jiggle = cos(gaitProgress * 2.0) * 0.02
        body.orientation = simd_quatf(angle: sway, axis: [0, 0, 1]) * simd_quatf(angle: jiggle, axis: [1, 0, 0])
        
        // Jello Squash & Stretch
        let squashAmplitude: Float = isHappyJumping ? 0.08 : 0.04
        let squash = Float(1.0) + sin(gaitProgress * 2.5) * squashAmplitude
        let stretch = 1.0 / sqrt(max(0.05, squash))
        
        // Micro-Jiggle
        let micro = 1.0 + sin(gaitProgress * 5.0) * 0.005
        body.scale = [stretch * micro, squash * micro, stretch * micro]
        
        // Determine if swimming
        let waterLevel: Float = -9.5
        let isSwimming = terrainH < waterLevel - 0.2
        
        // Diagonal-pair trot
        let limbRest: [SIMD3<Float>] = [
            [-0.35, -0.65, 0.3], [0.35, -0.65, 0.3],
            [-0.3,  -0.65, -0.4], [0.3,  -0.65, -0.4]
        ]
        
        // PADDLE LOGIC (Swimming)
        if isSwimming {
            // Half-submerged bobbing
            let bob = sin(gaitProgress * 1.5) * 0.08
            body.position.y = 0.3 + bob // Sits deeper in water
            
            // Paddle limbs (circular motion)
            for (i, limb) in limbs.enumerated() {
                let phaseOffset: Float = (i == 0 || i == 3) ? 0 : .pi
                let phase = gaitProgress * 1.8 + phaseOffset
                let pX = sin(phase) * 0.15
                let pY = cos(phase) * 0.15
                limb.position = [limbRest[i].x + pX, -0.2 + pY, limbRest[i].z] // Tuck legs up for swimming
                limb.orientation = simd_quatf(angle: .pi/4, axis: [1,0,0])
            }
            creatureRig.position.y = waterLevel
        } else {
            // Compute terrain normal and derive tilt from it
            let eps: Float = 0.4
            let hL = getTerrainHeight(at: creatureRig.position + [-eps, 0, 0])
            let hR = getTerrainHeight(at: creatureRig.position + [ eps, 0, 0])
            let hD = getTerrainHeight(at: creatureRig.position + [0, 0, -eps])
            let hU = getTerrainHeight(at: creatureRig.position + [0, 0,  eps])
            // Build the surface normal
            let terrainNormal = normalize(SIMD3<Float>((hL - hR) / (2 * eps), 1.0, (hD - hU) / (2 * eps)))
            let tiltQuat = simd_quatf(from: [0, 1, 0], to: terrainNormal)
            
            // Final rig orientation = terrain tilt * facing direction
            let facingRot = simd_quatf(angle: currentFacingAngle, axis: [0, 1, 0])
            creatureRig.orientation = tiltQuat * facingRot
                
                // Body Hop & Animation
                let hopAmplitude: Float = isHappyJumping ? 0.12 : 0.05
                let hop = abs(sin(gaitProgress * 2.0)) * hopAmplitude
                body.position.y = 0.65 + hop // Relative to the tilted rig
                
                // Combine sway/jiggle ONLY on the body
                body.orientation = simd_quatf(angle: sway, axis: [0, 0, 1]) * simd_quatf(angle: jiggle, axis: [1, 0, 0])
            
            // Diagonal-pair trot
            for (i, limb) in limbs.enumerated() {
                let phaseOffset: Float = (i == 0 || i == 3) ? 0 : .pi
                let phase = gaitProgress * 2.0 + phaseOffset
                let lift = max(0, sin(phase)) * 0.2
                let swing = -cos(phase) * 0.18
                limb.position = [limbRest[i].x, -0.65 + lift, limbRest[i].z + swing]
                limb.orientation = simd_quatf(real: 1, imag: .zero)
            }
            creatureRig.position.y = terrainH
        }
    }
    
    private func animateIdle(_ creatureRig: Entity) {
        guard let body = creatureRig.children.first else { return }
        idleProgress += 0.035
        
        // Balanced breathing pulse
        let pulse = Float(1.0) + sin(idleProgress) * 0.035
        let sway = sin(idleProgress * 0.5) * 0.02
        
        body.scale = [1.02 - (pulse * 0.02), pulse, 1.02 - (pulse * 0.02)]
        body.orientation = simd_quatf(angle: sway, axis: [0, 0, 1])
        let terrainH = getTerrainHeight(at: creatureRig.position)
        let waterLevel: Float = -9.5
        let isSwimming = terrainH < waterLevel - 0.2
        
        if isSwimming {
            let bob = sin(idleProgress * 0.8) * 0.05
            body.position.y = 0.3 + bob
            creatureRig.position.y = waterLevel
            for (i, limb) in limbs.enumerated() { 
                limb.position.y = -0.2 + sin(idleProgress + Float(i)) * 0.05 
            }
        } else {
            body.position.y = 0.65
            creatureRig.position.y = terrainH
            for limb in limbs { limb.position.y = -0.65 }
        }
    }
    
    // TEXTURE GENERATORS
    private func generateSkyGradientTexture() -> TextureResource {
        let size = CGSize(width: 256, height: 512)
        let renderer = ImageRenderer(content:
                                        Rectangle()
            .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.8, blue: 0.9), Color(red: 0.6, green: 0.8, blue: 1.0)], startPoint: .top, endPoint: .bottom))
            .frame(width: size.width, height: size.height)
        )
        return try! TextureResource(image: renderer.cgImage!, options: .init(semantic: .color))
    }
    
    private func loadTexture(at path: String) -> TextureResource? {
        // 1. Try Bundle (for when assets are added to project)
        let filename = URL(fileURLWithPath: path).lastPathComponent
        if let bundleURL = Bundle.main.url(forResource: filename, withExtension: nil),
           let tex = try? TextureResource.load(contentsOf: bundleURL) {
            return tex
        }
        
        // 2. Try Absolute Path (Dev environment/Simulator)
        if let image = UIImage(contentsOfFile: path),
           let cgImage = image.cgImage {
            return try? TextureResource(image: cgImage, options: .init(semantic: .color))
        }
        
        return nil
    }
    
    private func generateTiledGrassTexture() -> TextureResource {
        let size = CGSize(width: 1024, height: 1024)
        let renderer = ImageRenderer(content:
            ZStack {
                Color(red: 0.1, green: 0.35, blue: 0.1) // Lush green soil base
                
                // 8000 blades for extreme density
                ForEach(0..<8000) { i in
                    let x = CGFloat.random(in: 0...1024)
                    let y = CGFloat.random(in: 0...1024)
                    let height = CGFloat.random(in: 8...24)
                    let width = CGFloat.random(in: 1...3)
                    let angle = Double.random(in: -20...20)
                    
                    // Varying greens for realism
                    let greenVar = Double.random(in: 0.3...0.7)
                    let color = Color(red: greenVar * 0.4, green: greenVar, blue: greenVar * 0.2)
                    
                    Rectangle()
                        .fill(color)
                        .frame(width: width, height: height)
                        .rotationEffect(.degrees(angle))
                        .offset(x: x - 512, y: y - 512)
                        .shadow(color: .black.opacity(0.3), radius: 1, x: 1, y: 1) // Micro-shadows for depth
                }
                
                // Add some clovers/flowers
                ForEach(0..<200) { _ in
                    Circle()
                        .fill(Color.white.opacity(0.8))
                        .frame(width: 4, height: 4)
                        .position(x: .random(in: 0...1024), y: .random(in: 0...1024))
                }
            }
            .frame(width: size.width, height: size.height)
        )
        if let cgImage = renderer.cgImage {
            return try! TextureResource(image: cgImage, options: .init(semantic: .color))
        }
        return generateSkyGradientTexture()
    }
    
    private func generateProceduralSky() -> TextureResource {
        let size = CGSize(width: 1024, height: 1024)
        let renderer = ImageRenderer(content:
            ZStack {
                LinearGradient(colors: [.blue, .cyan, .white], startPoint: .top, endPoint: .bottom)
                
                // Procedural Cloud Puffs
                ForEach(0..<20) { _ in
                    Circle()
                        .fill(Color.white.opacity(0.3))
                        .frame(width: CGFloat.random(in: 100...300), height: CGFloat.random(in: 50...150))
                        .blur(radius: 40)
                        .position(x: .random(in: 0...1024), y: .random(in: 0...400))
                }
            }
            .frame(width: size.width, height: size.height)
        )
        if let cgImage = renderer.cgImage {
            return try! TextureResource(image: cgImage, options: .init(semantic: .color))
        }
        return generateSkyGradientTexture()
    }
    
    private func generateGridGrassPatch(count: Int, size: Float, centerX: Float, centerZ: Float) -> ModelEntity? {
        var desc = MeshDescriptor(name: "GrassPatch_\(centerX)_\(centerZ)")
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var normals: [SIMD3<Float>] = []
        
        let halfSize = size / 2.0
        
        for i in 0..<count {
            // Square distribution
            let localX = randomFloat(in: -halfSize...halfSize)
            let localZ = randomFloat(in: -halfSize...halfSize)
            
            // Circular mask so the global shape remains a circle
            let worldX = centerX + localX
            let worldZ = centerZ + localZ
            if length(SIMD2<Float>(worldX, worldZ)) > 200.0 { continue }
            
            let y = getTerrainHeight(at: [worldX, 0, worldZ])
            
            if y < -8.0 { continue } // Keep grass off the sandy beach
            
            let height = randomFloat(in: 0.1...0.25)
            let width = Float(0.002) // 1px needle look
            let angle = randomFloat(in: 0...Float.pi)
            
            let vIndex = UInt32(positions.count)
            
            let cosA = cos(angle) * width
            let sinA = sin(angle) * width
            
            // Straight Line Quad (in local space)
            let p1 = SIMD3<Float>(localX - cosA, y, localZ - sinA)
            let p2 = SIMD3<Float>(localX + cosA, y, localZ + sinA)
            let p3 = SIMD3<Float>(localX + cosA, y + height, localZ + sinA)
            let p4 = SIMD3<Float>(localX - cosA, y + height, localZ - sinA)
            
            positions.append(contentsOf: [p1, p2, p3, p4])
            normals.append(contentsOf: [[0, 1, 0], [0, 1, 0], [0, 1, 0], [0, 1, 0]])
            
            indices.append(contentsOf: [vIndex, vIndex + 1, vIndex + 2, vIndex, vIndex + 2, vIndex + 3])
        }
        
        if positions.isEmpty { return nil }
        
        desc.positions = MeshBuffer(positions)
        desc.primitives = .triangles(indices)
        desc.normals = MeshBuffer(normals)
        
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return nil }
        
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: .init(red: 0.4, green: 0.8, blue: 0.2, alpha: 1.0)) // Vibrant 1px green
        mat.roughness = 1.0
        mat.specular = .init(floatLiteral: 0.0)
        
        return ModelEntity(mesh: mesh, materials: [mat])
    }
    
    private func setupWater(anchor: Entity, level: Float) {
        // Box prevents RealityKit culling transparent single-sided planes
        let waterMesh = MeshResource.generateBox(width: 2000, height: 2.0, depth: 2000)
        
        var waterMat = PhysicallyBasedMaterial()
        // Caribbean blue with high specularity — makes it look wet and reflective
        waterMat.baseColor = .init(tint: UIColor(red: 0.02, green: 0.55, blue: 0.78, alpha: 1.0))
        waterMat.roughness = .init(floatLiteral: 0.05)   // Almost mirror-smooth
        waterMat.metallic  = .init(floatLiteral: 0.15)   // Slight metallic sheen for sky reflection
        waterMat.clearcoat = .init(floatLiteral: 1.0)    // Glass-like top coat
        waterMat.clearcoatRoughness = .init(floatLiteral: 0.02)
        waterMat.blending  = .transparent(opacity: .init(floatLiteral: 0.88))
        
        let waterEntity = ModelEntity(mesh: waterMesh, materials: [waterMat])
        waterEntity.position.y = -10.5  // Top surface sits at -9.5
        anchor.addChild(waterEntity)
        self.waterEntity = waterEntity
    }
    
    private func generatePastelGradientTexture() -> TextureResource {
        let size = CGSize(width: 256, height: 256)
        let renderer = ImageRenderer(content:
                                        Rectangle()
            .fill(LinearGradient(colors: [Color(red: 0.7, green: 0.85, blue: 1.0), Color(red: 1.0, green: 0.75, blue: 0.85)], startPoint: .top, endPoint: .bottom))
            .frame(width: size.width, height: size.height)
        )
        return try! TextureResource(image: renderer.cgImage!, options: .init(semantic: .color))
    }
    
    private func generateElevationTexture() -> TextureResource {
        let size = CGSize(width: 8, height: 512)
        let renderer = ImageRenderer(content:
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.85, green: 0.78, blue: 0.58), location: 0.0),   // Deep sandy shore
                    .init(color: Color(red: 0.92, green: 0.86, blue: 0.62), location: 0.20),  // Sandy beach
                    .init(color: Color(red: 0.55, green: 0.72, blue: 0.30), location: 0.25),  // Grass edge fade-in
                    .init(color: Color(red: 0.25, green: 0.58, blue: 0.18), location: 0.40),  // Lush green grass
                    .init(color: Color(red: 0.18, green: 0.52, blue: 0.14), location: 0.65),  // Deeper green
                    .init(color: Color(red: 0.28, green: 0.45, blue: 0.18), location: 0.85),  // Hilltop with slight olive tone
                    .init(color: Color(red: 0.38, green: 0.30, blue: 0.22), location: 1.0)    // Exposed rock at peaks
                ],
                startPoint: .bottom,
                endPoint: .top
            )
            .frame(width: size.width, height: size.height)
        )
        return try! TextureResource(image: renderer.cgImage!, options: .init(semantic: .color))
    }
    
    private func addFaceToCreature(_ body: Entity) {
        let eyeMesh = MeshResource.generateSphere(radius: 0.11)
        var eyeMat = PhysicallyBasedMaterial()
        eyeMat.baseColor = .init(tint: .black)
        eyeMat.roughness = 0.0
        eyeMat.metallic = 0.9
        
        let lEye = ModelEntity(mesh: eyeMesh, materials: [eyeMat])
        lEye.position = [-0.25, 0.22, 0.72]
        body.addChild(lEye)
        
        let rEye = ModelEntity(mesh: eyeMesh, materials: [eyeMat])
        rEye.position = [0.25, 0.22, 0.72]
        body.addChild(rEye)
        
        self.eyeEntities = [lEye, rEye]
        
        // Add Mouth Placeholder (will be updated by updateFacialExpression)
        let mouthMesh = MeshResource.generatePlane(width: 0.4, height: 0.2)
        var mouthMat = PhysicallyBasedMaterial()
        mouthMat.blending = .transparent(opacity: 0.8)
        let mouth = ModelEntity(mesh: mouthMesh, materials: [mouthMat])
        mouth.position = [0, 0.05, 0.81]
        mouth.orientation = simd_quatf(angle: 0.2, axis: [1, 0, 0])
        body.addChild(mouth)
        self.mouthEntity = mouth
        
        // Add Blushes (Cheeks)
        addBlushes(to: body)
        
        updateFacialExpression(.idle)
    }
    
    private func addBlushes(to body: Entity) {
        let blushMesh = MeshResource.generatePlane(width: 0.22, height: 0.22)
        var blushMat = PhysicallyBasedMaterial()
        blushMat.baseColor = .init(tint: .init(red: 1.0, green: 0.7, blue: 0.6, alpha: 0.4))
        blushMat.roughness = 1.0
        blushMat.blending = .transparent(opacity: 0.5)
        
        let lBlush = ModelEntity(mesh: blushMesh, materials: [blushMat])
        lBlush.position = [-0.45, 0.0, 0.78]
        lBlush.orientation = simd_quatf(angle: 0.1, axis: [1, 0, 0])
        body.addChild(lBlush)
        self.blushEntities.append(lBlush)
        
        let rBlush = ModelEntity(mesh: blushMesh, materials: [blushMat])
        rBlush.position = [0.45, 0.0, 0.78]
        rBlush.orientation = simd_quatf(angle: 0.1, axis: [1, 0, 0])
        body.addChild(rBlush)
        self.blushEntities.append(rBlush)
    }
    
    private func updateFacialExpression(_ expression: FacialExpression) {
        guard let mouth = mouthEntity else { return }
        self.currentExpression = expression
        
        // Toggle Blushes based on expression
        let blushesEnabled = (expression == .happy || expression == .surprised)
        for blush in blushEntities { blush.isEnabled = blushesEnabled }
        
        let renderer = ImageRenderer(content:
                                        Path { path in
            switch expression {
            case .idle:
                path.move(to: CGPoint(x: 30, y: 25))
                path.addQuadCurve(to: CGPoint(x: 98, y: 25), control: CGPoint(x: 64, y: 45))
            case .happy:
                path.move(to: CGPoint(x: 20, y: 15))
                path.addQuadCurve(to: CGPoint(x: 108, y: 15), control: CGPoint(x: 64, y: 65))
            case .surprised:
                path.addEllipse(in: CGRect(x: 44, y: 10, width: 40, height: 44))
            case .determined:
                path.move(to: CGPoint(x: 40, y: 32))
                path.addLine(to: CGPoint(x: 88, y: 32))
            case .sleepy:
                path.move(to: CGPoint(x: 40, y: 45))
                path.addQuadCurve(to: CGPoint(x: 88, y: 45), control: CGPoint(x: 64, y: 35))
            }
        }
            .stroke(.black.opacity(0.8), style: StrokeStyle(lineWidth: 12, lineCap: .round))
            .frame(width: 128, height: 64)
            .padding()
        )
        
        // Dynamic 3D Eye Rig
        if eyeEntities.count >= 2 {
            let lEye = eyeEntities[0]
            let rEye = eyeEntities[1]
            switch expression {
            case .idle:
                lEye.transform.scale = [1, 1, 1]
                rEye.transform.scale = [1, 1, 1]
                lEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                rEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                lEye.position = [-0.25, 0.22, 0.72]
                rEye.position = [0.25, 0.22, 0.72]
            case .happy:
                lEye.transform.scale = [1.2, 1.3, 1]
                rEye.transform.scale = [1.2, 1.3, 1]
                lEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                rEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                lEye.position = [-0.25, 0.25, 0.72]
                rEye.position = [0.25, 0.25, 0.72]
            case .surprised:
                lEye.transform.scale = [1.5, 1.5, 1.5]
                rEye.transform.scale = [1.5, 1.5, 1.5]
                lEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                rEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                lEye.position = [-0.25, 0.22, 0.72]
                rEye.position = [0.25, 0.22, 0.72]
            case .determined:
                lEye.transform.scale = [1.1, 0.7, 1]
                rEye.transform.scale = [1.1, 0.7, 1]
                lEye.orientation = simd_quatf(angle: -0.2, axis: [0,0,1])
                rEye.orientation = simd_quatf(angle: 0.2, axis: [0,0,1])
                lEye.position = [-0.25, 0.20, 0.72]
                rEye.position = [0.25, 0.20, 0.72]
            case .sleepy:
                lEye.transform.scale = [1.0, 0.15, 1.0]
                rEye.transform.scale = [1.0, 0.15, 1.0]
                lEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                rEye.orientation = simd_quatf(angle: 0, axis: [0,0,1])
                lEye.position = [-0.25, 0.15, 0.72]
                rEye.position = [0.25, 0.15, 0.72]
            }
        }
        
        if let cgImage = renderer.cgImage, let tex = try? TextureResource(image: cgImage, options: .init(semantic: .color)) {
            var mat = mouth.model?.materials.first as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
            mat.baseColor = .init(texture: .init(tex))
            mouth.model?.materials = [mat]
        }
    }
    
    func spawnBeachBall(overHead: Bool = false) {
        let radius: Float = 0.5
        let mesh = MeshResource.generateSphere(radius: radius)
        let texture = generateBeachBallTexture()
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(texture: .init(texture))
        mat.roughness = 0.1
        mat.clearcoat = 1.0
        
        let ball = ModelEntity(mesh: mesh, materials: [mat])
        
        let filter = CollisionFilter(group: itemGroup, mask: .all)
        ball.components.set(CollisionComponent(shapes: [.generateSphere(radius: radius)], filter: filter))
        
        let physics = PhysicsBodyComponent(massProperties: .init(mass: 1.5), material: .generate(friction: 0.4, restitution: 0.85), mode: .dynamic)
        ball.components.set(physics)
        
        if overHead, let creature = creatureEntity {
            let pos = creature.position(relativeTo: nil)
            ball.position = [pos.x, pos.y + 2.5, pos.z]
        } else {
            let x = Float.random(in: -5...5)
            let z = Float.random(in: -5...5)
            let h = getTerrainHeight(at: [x, 0, z])
            ball.position = [x, h + 1.5, z]
        }
        
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(ball)
        arView.scene.addAnchor(anchor)
        self.ballEntity = ball
        // Removed from horizontalObstacles to allow 'Kicking' overlap
    }
    
    private func generateBeachBallTexture() -> TextureResource {
        let size = CGSize(width: 512, height: 256)
        let renderer = ImageRenderer(content:
                                        HStack(spacing: 0) {
            Color.red.frame(width: size.width / 3)
            Color.yellow.frame(width: size.width / 3)
            Color.cyan.frame(width: size.width / 3)
        }
            .frame(width: size.width, height: size.height)
        )
        return try! TextureResource(image: renderer.cgImage!, options: .init(semantic: .color))
    }
    
    private func updateWind() {
        let deltaTime: Float = 1.0 / 30.0
        let targetIntensity = weather == .stormy ? currentEnvironment.windIntensityStormy : currentEnvironment.windIntensitySunny
        let targetFrequency = weather == .stormy ? 2.0 : 1.0
        
        currentWindIntensity = simd_mix(currentWindIntensity, targetIntensity, 0.01)
        currentWindFrequency = simd_mix(currentWindFrequency, Float(targetFrequency), 0.01)
        
        // Accumulate phase to keep motion continuous during frequency shifts
        currentWindPhase += deltaTime * currentWindFrequency
        
        for tree in natureEntities {
            if !tree.isEnabled { continue }
            // Use spatial offset (position.x) so trees don't all sway in perfect unison
            let sway = sin(currentWindPhase + tree.position.x) * currentWindIntensity
            tree.orientation = simd_quatf(angle: sway, axis: [1, 0, 1])
        }
    }
    
    func seekShelter() {
        guard let creature = creatureEntity else { return }
        
        // Find Shelter if it exists, otherwise find a tree
        if let shelter = shelterEntity {
            // Target is DIRECTLY UNDER the umbrella
            self.targetPosition = shelter.position
            self.currentObjective = .seekSleep
            self.isWalking = true
        } else if !natureEntities.isEmpty {
            let nearestTree = natureEntities.min(by: {
                length(creature.position - $0.position) < length(creature.position - $1.position)
            })
            if let tree = nearestTree {
                self.targetPosition = tree.position + [0.8, 0, 0.8]
                self.currentObjective = .seekSleep
                self.isWalking = true
            }
        }
    }
    
    // TERRAIN ENGINE HELPERS
    private func getTerrainHeight(at position: SIMD3<Float>) -> Float {
        let value = noise.value(atPosition: [position.x * 0.05, position.z * 0.05])
        var h = Float(value) * 15.0
        
        // Island Falloff: Create a circular island effect that tapers into the water
        let dist = length(position * [1, 0, 1])
        let maxRadius: Float = 360.0
        let falloffStart: Float = 240.0 // Taper begins 240m from center
        
        if dist > falloffStart {
            let t = min(1.0, (dist - falloffStart) / (maxRadius - falloffStart))
            let multiplier = 1.0 - (t * t) // Quadratic curve for a natural look
            // Taper down towards -15.0 (water level is -9.5)
            h = (h + 15.0) * multiplier - 15.0
        }
        
        return h
    }
    
    private func generateDirtFoundation(width: Float, depth: Float, segments: Int, baseDepth: Float) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        
        let stepX = width / Float(segments)
        let stepZ = depth / Float(segments)
        
        // 1. Generate the Contour Map (Matching the top hills)
        var topVerts: [SIMD3<Float>] = []
        for z in 0...segments {
            for x in 0...segments {
                let xPos = Float(x) * stepX - (width / 2)
                let zPos = Float(z) * stepZ - (depth / 2)
                let yPos = getTerrainHeight(at: [xPos, 0, zPos])
                topVerts.append([xPos, yPos - 0.11, zPos]) // Shifted slightly more to prevent z-fighting
            }
        }
        
        // 2. SIDE WALLS (North, South, East, West)
        // This is where the 'cross-section' look comes from
        let wallTopYForIndex: (Int, Int) -> Float = { x, z in
            let idx = z * (segments + 1) + x
            return topVerts[idx].y
        }
        
        // Helper to add a quad with tiling UVs
        func addQuad(p1: SIMD3<Float>, p2: SIMD3<Float>, p3: SIMD3<Float>, p4: SIMD3<Float>, u: Float, vTop: Float, vBottom: Float) {
            let startIdx = UInt32(positions.count)
            let uWidth: Float = 0.25 // Texture density
            positions.append(contentsOf: [p1, p2, p3, p4])
            normals.append(contentsOf: [normalize(cross(p2-p1, p3-p1)), normalize(cross(p2-p1, p3-p1)), normalize(cross(p2-p1, p3-p1)), normalize(cross(p2-p1, p3-p1))])
            uvs.append(contentsOf: [[u, vBottom], [u + uWidth, vBottom], [u + uWidth, vTop], [u, vTop]])
            indices.append(contentsOf: [startIdx, startIdx+1, startIdx+2, startIdx, startIdx+2, startIdx+3])
        }
        
        // West & East Walls
        for z in 0..<segments {
            let z1 = Float(z) * stepZ - (width/2)
            let z2 = Float(z+1) * stepZ - (width/2)
            
            // West (x=0)
            let wY1 = wallTopYForIndex(0, z)
            let wY2 = wallTopYForIndex(0, z+1)
            addQuad(p1: [-width/2, -baseDepth, z1], p2: [-width/2, -baseDepth, z2], p3: [-width/2, wY2, z2], p4: [-width/2, wY1, z1], u: Float(z) * (stepZ / 4.0), vTop: wY1 / 4.0, vBottom: -baseDepth / 4.0)
            
            // East (x=segments)
            let eY1 = wallTopYForIndex(segments, z)
            let eY2 = wallTopYForIndex(segments, z+1)
            addQuad(p1: [width/2, -baseDepth, z2], p2: [width/2, -baseDepth, z1], p3: [width/2, eY1, z1], p4: [width/2, eY2, z2], u: Float(z) * (stepZ / 4.0), vTop: eY1 / 4.0, vBottom: -baseDepth / 4.0)
        }
        
        // North & South Walls
        for x in 0..<segments {
            let x1 = Float(x) * stepX - (width/2)
            let x2 = Float(x+1) * stepX - (width/2)
            
            // South (z=0)
            let sY1 = wallTopYForIndex(x, 0)
            let sY2 = wallTopYForIndex(x+1, 0)
            addQuad(p1: [x2, -baseDepth, -width/2], p2: [x1, -baseDepth, -width/2], p3: [x1, sY1, -width/2], p4: [x2, sY2, -width/2], u: Float(x) * (stepX / 4.0), vTop: sY1 / 4.0, vBottom: -baseDepth / 4.0)
            
            // North (z=segments)
            let nY1 = wallTopYForIndex(x, segments)
            let nY2 = wallTopYForIndex(x+1, segments)
            addQuad(p1: [x1, -baseDepth, width/2], p2: [x2, -baseDepth, width/2], p3: [x2, nY2, width/2], p4: [x1, nY1, width/2], u: Float(x) * (stepX / 4.0), vTop: nY1 / 4.0, vBottom: -baseDepth / 4.0)
        }
        
        // 3. Bottom Face
        let bIdx = UInt32(positions.count)
        positions.append(contentsOf: [[-width/2, -baseDepth, -width/2], [width/2, -baseDepth, -width/2], [width/2, -baseDepth, width/2], [-width/2, -baseDepth, width/2]])
        normals.append(contentsOf: [[0,-1,0], [0,-1,0], [0,-1,0], [0,-1,0]])
        uvs.append(contentsOf: [[0,0], [1,0], [1,1], [0,1]])
        indices.append(contentsOf: [bIdx, bIdx+2, bIdx+1, bIdx, bIdx+3, bIdx+2])
        
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.textureCoordinates = MeshBuffer(uvs)
        descriptor.primitives = .triangles(indices)
        
        return try! MeshResource.generate(from: [descriptor])
    }
    
    private func generateHillMesh(width: Float, depth: Float, segments: Int) -> ModelEntity {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        
        let stepX = width / Float(segments)
        let stepZ = depth / Float(segments)
        
        for z in 0...segments {
            for x in 0...segments {
                let xPos = Float(x) * stepX - (width / 2)
                let zPos = Float(z) * stepZ - (depth / 2)
                let yPos = getTerrainHeight(at: [xPos, 0, zPos])
                positions.append([xPos, yPos, zPos])
                
                // Elevation mapping for 1D texture gradient (-15m to 15m mapped to 0.0 to 1.0)
                let vCoord = min(max((yPos + 15.0) / 30.0, 0.0), 1.0)
                uvs.append([0.5, vCoord])
                
                // Calculate accurate normal via gradient sampling
                let eps: Float = 0.1
                let hX = getTerrainHeight(at: [xPos + eps, 0, zPos]) - getTerrainHeight(at: [xPos - eps, 0, zPos])
                let hZ = getTerrainHeight(at: [xPos, 0, zPos + eps]) - getTerrainHeight(at: [xPos, 0, zPos - eps])
                let normal = normalize(SIMD3<Float>(-(hX / (2 * eps)), 1.0, -(hZ / (2 * eps))))
                normals.append(normal)
            }
        }
        
        for z in 0..<segments {
            for x in 0..<segments {
                let row1 = UInt32(z * (segments + 1))
                let row2 = UInt32((z + 1) * (segments + 1))
                // Triangle 1: CCW (p1, p3, p2)
                indices.append(contentsOf: [row1 + UInt32(x), row2 + UInt32(x), row1 + UInt32(x + 1)])
                // Triangle 2: CCW (p2, p3, p4)
                indices.append(contentsOf: [row1 + UInt32(x + 1), row2 + UInt32(x), row2 + UInt32(x + 1)])
            }
        }
        
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.textureCoordinates = MeshBuffer(uvs)
        descriptor.primitives = .triangles(indices)
        
        let mesh = try! MeshResource.generate(from: [descriptor])
        let entity = ModelEntity(mesh: mesh)
        
        // PIXEL-PERFECT TERRAIN COLLISION: iOS 15+ Static Mesh
        let groundCollisionFilter = CollisionFilter(group: groundGroup, mask: itemGroup)
        
        Task { @MainActor in
            do {
                let shape = try await ShapeResource.generateStaticMesh(from: mesh)
                entity.components.set(CollisionComponent(shapes: [shape], filter: groundCollisionFilter))
                entity.components.set(PhysicsBodyComponent(mode: .static))
            } catch {
                print("Failed to generate static mesh collision for terrain: \(error)")
            }
        }
        
        return entity
    }
    
    private func addBoundaryWalls(size: Float) {
        let wallThickness: Float = 3.0
        let wallHeight: Float = 12.0
        let halfSize = (size / 2) + (wallThickness / 2)
        
        let wallMesh = MeshResource.generateBox(width: size + wallThickness * 2, height: wallHeight, depth: wallThickness)
        let sideWallMesh = MeshResource.generateBox(width: wallThickness, height: wallHeight, depth: size + wallThickness * 2)
        
        // Invisible Material
        var invisibleMat = PhysicallyBasedMaterial()
        invisibleMat.blending = .transparent(opacity: 0.0)
        
        let filter = CollisionFilter(group: environmentGroup, mask: .all)
        
        func createWall(pos: SIMD3<Float>, mesh: MeshResource) {
            let wall = ModelEntity(mesh: mesh, materials: [invisibleMat])
            // Standardize box shape generation
            let shapes = [ShapeResource.generateBox(width: (mesh.bounds.max.x - mesh.bounds.min.x), height: wallHeight, depth: (mesh.bounds.max.z - mesh.bounds.min.z))]
            wall.components.set(CollisionComponent(shapes: shapes, filter: filter))
            wall.components.set(PhysicsBodyComponent(mode: .static))
            wall.position = pos
            self.horizontalObstacles.append(wall)
            let anchor = AnchorEntity(world: pos)
            anchor.addChild(wall)
            arView.scene.addAnchor(anchor)
        }
        
        createWall(pos: [0, wallHeight/2, halfSize], mesh: wallMesh) // Front
        createWall(pos: [0, wallHeight/2, -halfSize], mesh: wallMesh) // Back
        createWall(pos: [halfSize, wallHeight/2, 0], mesh: sideWallMesh) // Right
        createWall(pos: [halfSize, wallHeight/2, 0], mesh: sideWallMesh) // Right
        createWall(pos: [-halfSize, wallHeight/2, 0], mesh: sideWallMesh) // Left
    }
    
    // RAYCAST AI HELPERS
    private func checkPath(from start: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float {
        // Cast slightly above ground and precisely trace the slope of the steepest hills!
        let rayStart = start + [0, 0.5, 0]
        let endX = start.x + direction.x * length
        let endZ = start.z + direction.z * length
        let endY = getTerrainHeight(at: [endX, 0, endZ]) + 0.5
        let rayEnd = SIMD3<Float>(endX, endY, endZ)
        
        let hits = arView.scene.raycast(from: rayStart, to: rayEnd, query: .any, mask: environmentGroup, relativeTo: nil)
        if let firstHit = hits.first {
            return firstHit.distance
        }
        return length // Clear path
    }
    
    private func rotateVector(_ v: SIMD3<Float>, angle: Float) -> SIMD3<Float> {
        let rotation = simd_quatf(angle: angle, axis: [0, 1, 0])
        return simd_act(rotation, v)
    }
    
    // DEBUG HELPERS
    private func performStuckDiagnostic(currentPos: SIMD3<Float>, targetPos: SIMD3<Float>) {
        print("--- 🕵️ CREATURE STUCK DIAGNOSTICS ---")
        print("Distance to Target: \(length(targetPos - currentPos))m")
        
        // 1. Raycast Sweep
        let sweepAngles: [Float] = [0, .pi/4, .pi/2, 3 * .pi / 4, .pi, -3 * .pi / 4, -.pi / 2, -.pi / 4]
        for angle in sweepAngles {
            let dir = rotateVector([0,0,1], angle: angle)
            let dist = checkPath(from: currentPos, direction: dir, length: 4.0)
            if dist < 4.0 {
                print("Collision at \(Int(angle * 180 / .pi))°: \(dist)m hit detected")
            }
        }
        
        // 2. Proximity to Nature
        for (i, tree) in natureEntities.enumerated() {
            let d = length(tree.position - currentPos)
            if d < 1.5 {
                print("Nearest Tree [\(i)]: \(d)m away (1.58x Radius Trigger: 0.55m)")
            }
        }
        
        // 3. Boundary Check
        let distFromC = length(currentPos * [1,0,1])
        print("Distance from map center: \(distFromC)m (Wall at 20.0m)")
        print("--------------------------------")
    }
    
    
    private func updateCreatureAesthetics() {
        guard let body = creatureEntity?.children.first,
              let bodyMat = self.creatureBodyMaterial else { return }
        
        // Determine Target Mood Palette
        let targetColors = getPaletteForMood()
        
        // INTERPOLATE: Move current colors toward target colors
        var colorsChanged = false
        let lerpFactor: CGFloat = 0.02 // Adjust for transition speed
        
        for i in 0..<3 {
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
            currentMoodColors[i].getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            targetColors[i].getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            
            let newColor = UIColor(
                red: r1 + (r2 - r1) * lerpFactor,
                green: g1 + (g2 - g1) * lerpFactor,
                blue: b1 + (b2 - b1) * lerpFactor,
                alpha: a1 + (a2 - a1) * lerpFactor
            )
            
            // Minimal threshold check to avoid constant texture gen if identical
            if abs(r1 - r2) > 0.001 || abs(g1 - g2) > 0.001 || abs(b1 - b2) > 0.001 {
                currentMoodColors[i] = newColor
                colorsChanged = true
            }
        }
        
        // Only regenerate texture if the lerping actually moved the colors significantly
        if colorsChanged {
            if let newTexture = generateGummyTextureResource(colors: currentMoodColors) {
                var updatedMat = bodyMat
                updatedMat.baseColor = PhysicallyBasedMaterial.BaseColor(texture: .init(newTexture))
                updatedMat.emissiveColor = PhysicallyBasedMaterial.EmissiveColor(texture: .init(newTexture))
                updatedMat.emissiveIntensity = 0.25
                
                // Apply to body via ModelComponent
                if var model = body.components[ModelComponent.self] {
                    model.materials = [updatedMat]
                    body.components.set(model)
                }
                
                // Apply to limbs
                for limb in limbs {
                    if var model = limb.components[ModelComponent.self] {
                        model.materials = [updatedMat]
                        limb.components.set(model)
                    }
                }
                
                self.creatureBodyMaterial = updatedMat
            }
        }
    }
    
    private func getPaletteForMood() -> [UIColor] {
        if let creature = creatureModel {
            var colors: [UIColor] = []
            
            // Brightness dims if sad or tired
            let brightness: CGFloat = (currentNeeds.happiness < 0.4 || currentNeeds.energy < 0.4) ? 0.5 : 0.9
            
            colors.append(UIColor(hue: creature.hue / 360.0, saturation: 0.6, brightness: brightness, alpha: 1.0))
            if let hue2 = creature.hue2 {
                colors.append(UIColor(hue: hue2 / 360.0, saturation: 0.6, brightness: brightness, alpha: 1.0))
            }
            if let hue3 = creature.hue3 {
                colors.append(UIColor(hue: hue3 / 360.0, saturation: 0.6, brightness: brightness, alpha: 1.0))
            }
            
            // If they only picked 1 color, make it a 3-stop solid gradient to satisfy the generator
            if colors.count == 1 {
                return [colors[0], colors[0], colors[0]]
            }
            return colors
        }
        
        // Fallback Palette
        return [
            UIColor(red: 0.55, green: 0.80, blue: 1.00, alpha: 1.0),
            UIColor(red: 0.85, green: 0.65, blue: 0.95, alpha: 1.0),
            UIColor(red: 1.00, green: 0.95, blue: 1.00, alpha: 1.0)
        ]
    }
    
    private func generateGummyTextureResource(colors: [UIColor]) -> TextureResource? {
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        
        let image = renderer.image { ctx in
            // 1. SYMMETRIC GRADIENT: Matches edges (U=0 and U=1) to eliminate seams
            // Pattern: Color1 -> Color2 -> Color3 (center) -> Color2 -> Color1
            let symmetricColors: [CGColor]
            let symmetricLocations: [CGFloat]
            
            if colors.count == 3 {
                symmetricColors = [colors[0].cgColor, colors[1].cgColor, colors[2].cgColor, colors[1].cgColor, colors[0].cgColor]
                symmetricLocations = [0.0, 0.25, 0.5, 0.75, 1.0]
            } else {
                symmetricColors = [colors[0].cgColor, colors[1].cgColor, colors[0].cgColor]
                symmetricLocations = [0.0, 0.5, 1.0]
            }
            
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: symmetricColors as CFArray, locations: symmetricLocations)!
            
            // Horizontal sweep (The edges now match perfectly, creating a seamless wrap)
            ctx.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 256), end: CGPoint(x: 512, y: 256), options: [])
            
            // 2. Clear White Highlight Dots (Upper body)
            ctx.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.6).cgColor)
            for _ in 0..<20 {
                let x = CGFloat.random(in: 50...450)
                let y = CGFloat.random(in: 20...150)
                let r = CGFloat.random(in: 2...6)
                ctx.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
            }
            
            // 3. Peach Blushes (Centered around UV Front: U=0.25, x=128)
            let happiness = CGFloat(currentNeeds.happiness)
            let blushColor = UIColor(red: 1.0, green: 0.6, blue: 0.7, alpha: 0.5 * happiness).cgColor
            ctx.cgContext.setFillColor(blushColor)
            if happiness > 0.2 {
                ctx.cgContext.setShadow(offset: .zero, blur: 20, color: blushColor)
                // Centered around 384 (U=0.75) which is the Sphere's Front (Z+)
                ctx.cgContext.fillEllipse(in: CGRect(x: 52 + 256, y: 240, width: 60, height: 40))
                ctx.cgContext.fillEllipse(in: CGRect(x: 144 + 256, y: 240, width: 60, height: 40))
            }
        }
        
        if let cgImage = image.cgImage {
            return try? TextureResource(image: cgImage, options: .init(semantic: .color))
        }
        return nil
    }
    
    private func generateFoliage(anchor: AnchorEntity) {
        // Optimally generate a SINGLE mesh for all 5,000 blades
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var normals: [SIMD3<Float>] = []
        
        let bladeCount = 500000 // Increased count, but spread over a much larger area
        let w: Float = 0.002 // Needle thin
        let h_base: Float = 0.25 // Slightly shorter for "velvet" feel
        
        for _ in 0..<bladeCount {
            let x = Float.random(in: -390.0...390.0)
            let z = Float.random(in: -390.0...390.0)
            let y = getTerrainHeight(at: [x, 0, z])
            let baseIdx = UInt32(positions.count)
            
            // Random Variation
            let scale = Float.random(in: 0.8...1.2)
            let rotation = Float.random(in: 0...2 * .pi)
            let cosR = cos(rotation)
            let sinR = sin(rotation)
            
            // Plane 1 (Cross-Plane A)
            let p1 = SIMD3<Float>(x - w * cosR, y, z - w * sinR)
            let p2 = SIMD3<Float>(x + w * cosR, y, z + w * sinR)
            let p3 = SIMD3<Float>(x + w * cosR, y + h_base * scale, z + w * sinR)
            let p4 = SIMD3<Float>(x - w * cosR, y + h_base * scale, z - w * sinR)
            
            // Plane 2 (Cross-Plane B - Perpendicular)
            let p5 = SIMD3<Float>(x - w * sinR, y, z + w * cosR)
            let p6 = SIMD3<Float>(x + w * sinR, y, z - w * cosR)
            let p7 = SIMD3<Float>(x + w * sinR, y + h_base * scale, z - w * cosR)
            let p8 = SIMD3<Float>(x - w * sinR, y + h_base * scale, z + w * cosR)
            
            positions.append(contentsOf: [p1, p2, p3, p4, p5, p6, p7, p8])
            
            // Normals (approx up/out for lighting)
            let normalA = normalize(SIMD3<Float>(-sinR, 0, cosR))
            let normalB = normalize(SIMD3<Float>(cosR, 0, sinR))
            normals.append(contentsOf: [normalA, normalA, normalA, normalA, normalB, normalB, normalB, normalB])
            
            // Indices (Two-sided triangles)
            let quad1 = [0, 1, 2, 0, 2, 3].map { baseIdx + UInt32($0) }
            let quad2 = [4, 5, 6, 4, 6, 7].map { baseIdx + UInt32($0) }
            indices.append(contentsOf: quad1)
            indices.append(contentsOf: quad2)
        }
        
        var descriptor = MeshDescriptor(name: "GlobalMeadow")
        descriptor.positions = .init(positions)
        descriptor.normals = .init(normals)
        descriptor.primitives = .triangles(indices)
        
        if let mesh = try? MeshResource.generate(from: [descriptor]) {
            var mat = PhysicallyBasedMaterial()
            mat.baseColor = .init(tint: UIColor(red: 0.2, green: 0.5, blue: 0.2, alpha: 1.0))
            mat.roughness = 1.0
            mat.metallic = 0.0
            
            let meadow = ModelEntity(mesh: mesh, materials: [mat])
            anchor.addChild(meadow)
        }
        
        // Wildflowers (Added to tracking for foraging AI)
        let flowerMesh = MeshResource.generateSphere(radius: 0.1)
        for _ in 0..<1500 { // TRIPLED THE DENSITY for tropical lushness
            let x = Float.random(in: -320...320)
            let z = Float.random(in: -320...320)
            let h = getTerrainHeight(at: [x, 0, z])
            var fMat = PhysicallyBasedMaterial()
            fMat.baseColor = .init(tint: [
                UIColor.systemPink, 
                UIColor.systemYellow, 
                UIColor.systemOrange, 
                UIColor.systemPurple,
                UIColor.systemCyan,
                UIColor.white
            ].randomElement()!)
            let flower = ModelEntity(mesh: flowerMesh, materials: [fMat])
            flower.position = [x, h + 0.05, z]
            // Ensure flowers have NO collision so Bubbles flies right through them
            flower.components.remove(CollisionComponent.self)
            anchor.addChild(flower)
            self.wildflowerEntities.append(flower)
        }
    }
    
    // INTERACTIVE ACTIONS
    func spawnFoodPellet() {
        let pellet = ModelEntity(mesh: .generateSphere(radius: 0.12), materials: [PhysicallyBasedMaterial()])
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: .init(red: 0.6, green: 0.4, blue: 0.2, alpha: 1.0))
        mat.roughness = 0.8
        pellet.model?.materials = [mat]
        
        let filter = CollisionFilter(group: itemGroup, mask: .all)
        pellet.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.12)], filter: filter))
        pellet.components.set(PhysicsBodyComponent(massProperties: .init(mass: 0.5), material: .generate(friction: 0.8, restitution: 0.1), mode: .dynamic))
        
        // Launch from camera
        let camTransform = camera.transformMatrix(relativeTo: nil)
        let forward = -SIMD3<Float>(camTransform.columns.2.x, camTransform.columns.2.y, camTransform.columns.2.z)
        let spawnPos = camera.position(relativeTo: nil) + forward * 0.5
        
        pellet.position = spawnPos
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(pellet)
        arView.scene.addAnchor(anchor)
        activeFoodPellets.append(pellet)
        
        pellet.applyLinearImpulse(forward * 4.0, relativeTo: nil)
        
        // Immediate AI Response: Notice the food!
        if currentNeeds.energy > 0.2 {
            currentObjective = .seekFood
            pickNewAITarget()
        }
        
        // Failsafe: Remove after 30s
        DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) { [weak self] in
            self?.activeFoodPellets.removeAll(where: { $0 == pellet })
            pellet.removeFromParent()
        }
    }
    
    func commandSleep() {
        isSleeping = true
        currentObjective = .seekSleep
        // Sleep in place
        if let pos = creatureEntity?.position(relativeTo: nil) {
            self.targetPosition = [pos.x, 0, pos.z]
        }
        updateFacialExpression(.sleepy)
    }
    
    func wakeUp() {
        isSleeping = false
        updateFacialExpression(.idle)
        pickNewAITarget()
    }
    
    private func updateThoughts() {
        guard creatureEntity != nil else { return }
        
        // Change thought every 20 seconds
        if Date().timeIntervalSince(lastThoughtUpdate) < 20 {
            return
        }
        
        lastThoughtUpdate = Date()
        
        // Pick new thought based on personality and needs
        var pool: [String] = []
        
        // 1. Need-based thoughts
        if currentNeeds.hunger < 0.4 { pool.append("Something yummy would be nice.") }
        if currentNeeds.energy < 0.4 { pool.append("Dreaming of a soft cloud to sleep on.") }
        
        // 2. Internet News
        pool.append(contentsOf: liveNewsHeadlines)
        
        // 3. Personality musings
        let musings: [String]
        let personality = self.creatureModel?.personality ?? .curious
        switch personality {
        case .philosophical: musings = ["Why do I float? Why don't I sink?", "Are clouds just giant blobs of water?"]
        case .cynical: musings = ["The grass is always greener on the other side of the AR plane.", "Another day, another waddle."]
        case .joyous: musings = ["I love the way the wind tickles my edges!", "Today is the best day ever!"]
        case .sleepy: musings = ["I could go for a 100-year nap.", "Everything is so... soft."]
        default: musings = ["I wonder what's over that hill...", "The sky is so big."]
        }
        pool.append(contentsOf: musings)
        
        let chosenThought = pool.randomElement() ?? "..."
        self.creatureModel?.currentThought = chosenThought
    }
    
    // SPEECH & CONVERSATION ENGINE
    func processSpeech(text input: String, response: String) {
        guard let model = creatureModel else { return }
        let lowerInput = input.lowercased()
        
        let personality = model.personality ?? .curious
        
        // Contextual side effects (actions triggered by keywords)
        if lowerInput.contains("food") || lowerInput.contains("hungry") || lowerInput.contains("eat") {
             currentObjective = .seekFood
        } else if lowerInput.contains("play") || lowerInput.contains("ball") {
             currentObjective = .play
        } else if lowerInput.contains("sleep") || lowerInput.contains("tired") || lowerInput.contains("night") {
             commandSleep()
        } else if lowerInput.contains("wake") || lowerInput.contains("morning") {
             wakeUp()
        }
        
        spawnSpeechBubble(text: response)
        updateFacialExpression(personality == .joyous ? .happy : .idle)
    }
    
    private func spawnSpeechBubble(text: String) {
        speechBubbleEntity?.removeFromParent()
        guard let creature = creatureEntity else { return }
        
        let container = Entity()
        
        // Cartoon Style Solid Backing
        let maxWidth2: Float = 1.5
        let w = min(Float(text.count) * 0.08 + 0.5, maxWidth2)
        // Approximate height based on characters
        let h: Float = Float(text.count) > 30 ? 0.8 : 0.45
        let bgMesh = MeshResource.generateBox(width: w, height: h, depth: 0.04, cornerRadius: 0.22)
        let bgMat = UnlitMaterial(color: .white)
        let bg = ModelEntity(mesh: bgMesh, materials: [bgMat])
        container.addChild(bg)
        
        // Cartoon Tail (Points down to the creature)
        let tailMesh = MeshResource.generateCone(height: 0.2, radius: 0.1)
        let tail = ModelEntity(mesh: tailMesh, materials: [bgMat])
        // Rotate 180 degrees so the point faces downwards
        tail.orientation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        // Position at the bottom of the box, shifted slightly left for dynamic look
        let tailX = w > 0.8 ? -w / 4.0 : 0.0
        tail.position = [tailX, -h/2.0 - 0.08, 0]
        container.addChild(tail)
        
        // Text Wrapping Fix
        // Limit width to 1.5 meters max, and wrap to new lines
        let maxWidth: Float = 1.5
        let bubbleWidth = min(Float(text.count) * 0.08 + 0.5, maxWidth)
        let containerFrame = CGRect(x: -CGFloat(bubbleWidth)/2.0, y: -0.2, width: CGFloat(bubbleWidth), height: 1.0)
        
        let textMesh = MeshResource.generateText(text, extrusionDepth: 0.02, font: .systemFont(ofSize: 0.14, weight: .black), containerFrame: containerFrame, alignment: .center, lineBreakMode: .byWordWrapping)
        let textMat = UnlitMaterial(color: .black)
        let textEntity = ModelEntity(mesh: textMesh, materials: [textMat])
        
        // Center text
        let bounds = textEntity.visualBounds(relativeTo: nil)
        textEntity.position = [-bounds.center.x, -bounds.center.y, 0.03]
        container.addChild(textEntity)
        
        // Position above creature
        container.position = [0, 1.8, 0]
        
        // Pop-in Animation
        container.transform.scale = [0.01, 0.01, 0.01]
        var targetTransform = container.transform
        targetTransform.scale = [1, 1, 1]
        container.move(to: targetTransform, relativeTo: container.parent, duration: 0.3, timingFunction: .easeOut)
        
        // Link to creature for movement tracking
        creature.addChild(container)
        speechBubbleEntity = container
        
        // Auto-dismiss with pop-out shrink animation
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            if self?.speechBubbleEntity == container {
                var shrink = container.transform
                shrink.scale = [0.01, 0.01, 0.01]
                container.move(to: shrink, relativeTo: container.parent, duration: 0.2, timingFunction: .easeIn)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    container.removeFromParent()
                }
            }
        }
    }
}

@MainActor
class SpeechManager: ObservableObject {
    @Published var transcript: String = ""
    @Published var isListening: Bool = false
    @Published var isAuthorized: Bool = false
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    init() {
        checkPermissions()
    }
    
    func checkPermissions() {
        if let recognizer = speechRecognizer, recognizer.isAvailable {
             SFSpeechRecognizer.requestAuthorization { authStatus in
                Task { @MainActor in
                    self.isAuthorized = (authStatus == .authorized)
                }
            }
        }
    }
    
    func startListening() {
        guard isAuthorized, !isListening else { return }
        transcript = ""
        isListening = true
        do { try startRecording() } catch { stopListening() }
    }
    
    func stopListening() {
        audioEngine.stop()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine.inputNode.removeTap(onBus: 0)
        isListening = false
    }
    
    private func startRecording() throws {
        recognitionTask?.cancel()
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }
        request.shouldReportPartialResults = true
        
        let inputNode = audioEngine.inputNode
        recognitionTask = speechRecognizer?.recognitionTask(with: request) { result, error in
            if let result = result { self.transcript = result.bestTranscription.formattedString }
            if error != nil || result?.isFinal == true { self.stopListening() }
        }
        
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        audioEngine.prepare()
        try audioEngine.start()
    }
}

extension Entity {
    func addingChild(_ child: Entity) -> Entity {
        self.addChild(child)
        return self
    }
}

class PiPManager: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    static let shared = PiPManager()
    
    private var pipController: AVPictureInPictureController?
    private var playerLayer: AVPlayerLayer?
    private var sampleBufferLayer: AVSampleBufferDisplayLayer?
    
    // We'll use this to "render" the RealityKit view into PiP
    private var displayLink: CADisplayLink?
    private weak var arView: ARView?
    
    @Published var isPiPActive = false
    
    func setupPiP(with arView: ARView) {
        self.arView = arView
        
        // 1. Create a Sample Buffer Display Layer
        let sampleLayer = AVSampleBufferDisplayLayer()
        sampleLayer.videoGravity = .resizeAspectFill
        self.sampleBufferLayer = sampleLayer
        
        // 2. Create the PiP Controller with the sample buffer layer
        let contentSource = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: sampleLayer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.pipController = controller
        
        // 3. Setup DisplayLink to capture frames
        setupDisplayLink()
    }
    
    private func setupDisplayLink() {
        displayLink = CADisplayLink(target: self, selector: #selector(captureFrame))
        displayLink?.preferredFramesPerSecond = 20 // 20 FPS is plenty for a small PiP window
        displayLink?.add(to: .main, forMode: .common)
    }
    
    @objc private func captureFrame() {
        guard let arView = arView, let sampleLayer = sampleBufferLayer, pipController?.isPictureInPictureActive == true else { return }
        
        // Performance: Don't capture if not active
        if !isPiPActive { return }
        
        // Capture the ARView as an image
        UIGraphicsBeginImageContextWithOptions(arView.bounds.size, true, 1.0)
        arView.drawHierarchy(in: arView.bounds, afterScreenUpdates: false)
        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        
        guard let cgImage = image?.cgImage else { return }
        
        // Convert CGImage to CMSampleBuffer
        if let buffer = createSampleBuffer(from: cgImage) {
            sampleLayer.enqueue(buffer)
        }
    }
    
    func togglePiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = pipController else { return }
        
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            isPiPActive = true
            controller.startPictureInPicture()
        }
    }
    
    // Delegate Methods
    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isPiPActive = true
    }
    
    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isPiPActive = false
    }
    
    // Helper to convert CGImage to CMSampleBuffer (Simplified)
    private func createSampleBuffer(from image: CGImage) -> CMSampleBuffer? {
        let width = image.width
        let height = image.height
        
        var pixelBuffer: CVPixelBuffer?
        let attrs = [kCVPixelBufferCGImageCompatibilityKey: kCFBooleanTrue,
             kCVPixelBufferCGBitmapContextCompatibilityKey: kCFBooleanTrue] as CFDictionary
        
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }
        
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                width: width,
                                height: height,
                                bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        
        var sampleBuffer: CMSampleBuffer?
        var timimgInfo = CMSampleTimingInfo(duration: CMTime.invalid, presentationTimeStamp: CMTime(value: Int64(CACurrentMediaTime() * 1000), timescale: 1000), decodeTimeStamp: CMTime.invalid)
        
        var formatDesc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &formatDesc)
        
        if let desc = formatDesc {
            CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: desc, sampleTiming: &timimgInfo, sampleBufferOut: &sampleBuffer)
        }
        
        return sampleBuffer
    }
}

extension PiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    @objc func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    
    @objc func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
    
    @objc func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        return CMTimeRange(start: .zero, duration: .indefinite)
    }
    
    @objc func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        return false
    }
    
    @objc func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
}
