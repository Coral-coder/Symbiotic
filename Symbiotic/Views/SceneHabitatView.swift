import SwiftUI
import SceneKit

class HabitatSceneManager: ObservableObject {
    let scene = SCNScene()
    var creatureNode: SCNNode?
    var lLegNode: SCNNode?
    var rLegNode: SCNNode?
    
    @Published var isNight: Bool = false
    
    init() {
        setupBase()
    }
    
    private func setupBase() {
        // High-Quality Camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zFar = 100
        cameraNode.camera?.fieldOfView = 60
        cameraNode.position = SCNVector3(x: 0, y: 6, z: 14)
        cameraNode.look(at: SCNVector3(x: 0, y: 0, z: 0))
        cameraNode.name = "camera"
        scene.rootNode.addChildNode(cameraNode)
        
        // Soft Ambient Light
        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = 150
        let ambNode = SCNNode()
        ambNode.light = ambientLight
        scene.rootNode.addChildNode(ambNode)
        
        // Reflective Ground Plane
        let groundGeometry = SCNPlane(width: 50, height: 50)
        let groundMaterial = SCNMaterial()
        groundMaterial.diffuse.contents = UIColor.fromHex("ccfccb")
        groundMaterial.lightingModel = .physicallyBased
        groundMaterial.roughness.contents = 0.2
        groundMaterial.metalness.contents = 0.1
        groundGeometry.materials = [groundMaterial]
        
        let ground = SCNNode(geometry: groundGeometry)
        ground.eulerAngles.x = -Float.pi / 2
        ground.name = "ground"
        scene.rootNode.addChildNode(ground)
    }
    
    func setupGarden() {
        isNight = false
        clearEnvironment()
        
        scene.rootNode.childNode(withName: "ground", recursively: false)?.geometry?.firstMaterial?.diffuse.contents = UIColor.fromHex("a5d6a7")
        
        // High-Fidelity Directional Sun
        let sun = SCNLight()
        sun.type = .directional
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.shadowSampleCount = 16
        sun.shadowRadius = 8
        sun.intensity = 1200
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-Float.pi/3, Float.pi/4, 0)
        sunNode.name = "mainLight"
        scene.rootNode.addChildNode(sunNode)
        
        // Procedural 3D Environment (Trees, Bushes)
        for _ in 0..<12 {
            let tree = createDetailedTree()
            tree.position = SCNVector3(Float.random(in: -12...12), 0, Float.random(in: -12...12))
            scene.rootNode.addChildNode(tree)
        }
    }
    
    func setupBedroom() {
        isNight = true
        clearEnvironment()
        
        scene.rootNode.childNode(withName: "ground", recursively: false)?.geometry?.firstMaterial?.diffuse.contents = UIColor.fromHex("1a1c2c")
        
        // Warm Point Lamp (In SceneKit, Point light is called .omni)
        let lamp = SCNLight()
        lamp.type = .omni
        lamp.castsShadow = true
        lamp.shadowMode = .deferred
        lamp.shadowSampleCount = 8
        lamp.intensity = 1800
        lamp.color = UIColor.fromHex("ffd54f")
        lamp.attenuationEndDistance = 20
        let lNode = SCNNode()
        lNode.light = lamp
        lNode.position = SCNVector3(4, 5, -2)
        lNode.name = "mainLight"
        scene.rootNode.addChildNode(lNode)
        
        // 3D Bedroom Furniture
        let bed = SCNNode(geometry: SCNBox(width: 5, height: 1.2, length: 8, chamferRadius: 0.3))
        bed.geometry?.firstMaterial?.diffuse.contents = UIColor.fromHex("4a4d6b")
        bed.position = SCNVector3(-5, 0.6, -6)
        scene.rootNode.addChildNode(bed)
    }
    
    private func clearEnvironment() {
        scene.rootNode.enumerateChildNodes { (node, _) in
            if node.name != "camera" && node.name != "ground" && node.name != "creature" {
                node.removeFromParentNode()
            }
        }
    }
    
    func addCreature(color: UIColor) {
        if let existing = scene.rootNode.childNode(withName: "creature", recursively: true) {
            existing.removeFromParentNode()
        }
        
        let root = SCNNode()
        root.name = "creature"
        
        // Body
        let body = SCNNode(geometry: SCNCapsule(capRadius: 0.8, height: 2.2))
        body.geometry?.firstMaterial?.diffuse.contents = color
        body.geometry?.firstMaterial?.lightingModel = .physicallyBased
        body.position = SCNVector3(0, 1.1, 0)
        root.addChildNode(body)
        
        // Legs for waddling
        let limbGeom = SCNSphere(radius: 0.3)
        limbGeom.firstMaterial?.diffuse.contents = color
        
        lLegNode = SCNNode(geometry: limbGeom)
        lLegNode?.position = SCNVector3(-0.6, 0.1, 0.4)
        root.addChildNode(lLegNode!)
        
        rLegNode = SCNNode(geometry: limbGeom)
        rLegNode?.position = SCNVector3(0.6, 0.1, 0.4)
        root.addChildNode(rLegNode!)
        
        // Eyes
        let eyeGeom = SCNSphere(radius: 0.15)
        eyeGeom.firstMaterial?.diffuse.contents = UIColor.black
        let lEye = SCNNode(geometry: eyeGeom)
        lEye.position = SCNVector3(-0.35, 1.4, 0.65)
        root.addChildNode(lEye)
        
        let rEye = SCNNode(geometry: eyeGeom)
        rEye.position = SCNVector3(0.35, 1.4, 0.65)
        root.addChildNode(rEye)
        
        root.position = SCNVector3(0, 0, 0)
        scene.rootNode.addChildNode(root)
        self.creatureNode = root
        
        startWandering()
    }
    
    private func createDetailedTree() -> SCNNode {
        let treeNode = SCNNode()
        let trunk = SCNNode(geometry: SCNCylinder(radius: 0.15, height: 5))
        trunk.geometry?.firstMaterial?.diffuse.contents = UIColor.fromHex("5d4037")
        trunk.position = SCNVector3(0, 2.5, 0)
        treeNode.addChildNode(trunk)
        
        for i in 0..<3 {
            let foliage = SCNNode(geometry: SCNSphere(radius: 1.2 - CGFloat(i)*0.2))
            foliage.geometry?.firstMaterial?.diffuse.contents = UIColor.fromHex("81c784")
            foliage.position = SCNVector3(0, 3.5 + Float(i)*1.0, 0)
            treeNode.addChildNode(foliage)
        }
        
        return treeNode
    }
    
    private func startWandering() {
        guard let creature = creatureNode else { return }
        
        let wait = SCNAction.wait(duration: Double.random(in: 2...5))
        let move = SCNAction.run { [weak self] _ in
            self?.moveToRandomPosition()
        }
        
        creature.runAction(SCNAction.repeatForever(SCNAction.sequence([wait, move])))
    }
    
    private func moveToRandomPosition() {
        guard let creature = creatureNode else { return }
        
        let targetX = Float.random(in: -10...10)
        let targetZ = Float.random(in: -10...10)
        let targetPos = SCNVector3(targetX, 0, targetZ)
        
        let distance = hypot(targetX - creature.position.x, targetZ - creature.position.z)
        let duration = Double(distance) / 1.5
        
        let angle = atan2(targetX - creature.position.x, targetZ - creature.position.z)
        let rotate = SCNAction.rotateTo(x: 0, y: CGFloat(angle), z: 0, duration: 0.5)
        
        let move = SCNAction.move(to: targetPos, duration: duration)
        
        let waddle = SCNAction.customAction(duration: duration) { [weak self] (node, time) in
            let phase = Float(time) * 10
            self?.lLegNode?.position.y = 0.1 + abs(sin(phase)) * 0.3
            self?.rLegNode?.position.y = 0.1 + abs(cos(phase)) * 0.3
            node.position.y = abs(sin(phase * 2)) * 0.15
        }
        
        creature.runAction(SCNAction.sequence([rotate, SCNAction.group([move, waddle])]))
    }
}

struct SceneHabitatView: View {
    let creature: Creature
    @StateObject private var manager = HabitatSceneManager()
    
    var body: some View {
        ZStack {
            SceneView(
                scene: manager.scene,
                options: [.allowsCameraControl, .autoenablesDefaultLighting]
            )
            .ignoresSafeArea()
            .onAppear {
                let hour = Calendar.current.component(.hour, from: Date())
                let night = (hour < 6 || hour >= 19)
                
                if night {
                    manager.setupBedroom()
                } else {
                    manager.setupGarden()
                }
                
                manager.addCreature(color: UIColor(creature.color))
            }
        }
    }
}

extension UIColor {
    static func fromHex(_ hex: String) -> UIColor {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: hexSanitized).scanHexInt64(&rgb)
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgb & 0x0000FF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
