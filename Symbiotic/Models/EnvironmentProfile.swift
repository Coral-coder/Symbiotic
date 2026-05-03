import SwiftUI
import RealityKit

protocol HabitatEnvironment {
    var name: String { get }
    
    // Sky
    var skyTextureSunnyPath: String { get }
    var skyTextureStormyPath: String { get }
    
    // Ground
    var groundSurfaceTexturePath: String? { get } // Optional if procedural
    var groundBaseTexturePath: String { get }    // The Dirt/Rock cross-section
    
    // Nature & Decorations
    var rockTexturePath: String { get }
    var thatchTexturePath: String { get }
    var primaryNatureType: String { get }        // "Oak", "Cactus", etc.
    var ambientColorDay: UIColor { get }
    var ambientColorStorm: UIColor { get }
    
    // Physics
    var windIntensitySunny: Float { get }
    var windIntensityStormy: Float { get }
}

struct GardenEnvironment: HabitatEnvironment {
    let name = "Garden"
    
    let skyTextureSunnyPath = "skybox_clouds"
    let skyTextureStormyPath = "skybox_clouds"
    
    let groundSurfaceTexturePath: String? = nil // Procedural grass
    let groundBaseTexturePath = "Ground"
    
    let rockTexturePath = "Bark"
    let thatchTexturePath = "Bark"
    
    let primaryNatureType = "Oak"
    let ambientColorDay = UIColor.white
    let ambientColorStorm = UIColor(white: 0.6, alpha: 1.0)
    
    let windIntensitySunny: Float = 0.03
    let windIntensityStormy: Float = 0.12
}
