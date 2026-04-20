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
    
    let skyTextureSunnyPath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/hd_sunny_skybox_pano_1776599788478.png"
    let skyTextureStormyPath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/hd_stormy_skybox_pano_1776599807884.png"
    
    let groundSurfaceTexturePath: String? = nil // Procedural grass
    let groundBaseTexturePath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/realistic_dirt_cross_section_texture_1776600552762.png"
    
    let rockTexturePath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/stylized_rock_texture_1776488964053.png"
    let thatchTexturePath = "/Users/arakirley/.gemini/antigravity/brain/523e2905-0b47-46b7-bcd2-4caa0cd88fd2/rustic_lean_to_thatch_texture_1776489688254.png"
    
    let primaryNatureType = "Oak"
    let ambientColorDay = UIColor.white
    let ambientColorStorm = UIColor(white: 0.6, alpha: 1.0)
    
    let windIntensitySunny: Float = 0.03
    let windIntensityStormy: Float = 0.12
}
