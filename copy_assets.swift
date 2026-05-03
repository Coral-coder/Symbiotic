import Foundation
let fm = FileManager.default
let src1 = "/Users/arakirley/.gemini/antigravity/brain/0bfae0f0-321c-4a48-ae02-8eb4964059d1/underwater_sand_ripples_1777843449657.png"
let dest1 = "Symbiotic/Resources/underwater_sand_ripples.png"
let src2 = "/Users/arakirley/.gemini/antigravity/brain/0bfae0f0-321c-4a48-ae02-8eb4964059d1/tropical_sky_clouds_horizon_1777840113987.png"
let dest2 = "Symbiotic/Resources/tropical_sky_clouds_horizon.png"

do {
    if fm.fileExists(atPath: dest1) { try fm.removeItem(atPath: dest1) }
    if fm.fileExists(atPath: dest2) { try fm.removeItem(atPath: dest2) }
    try fm.copyItem(atPath: src1, toPath: dest1)
    try fm.copyItem(atPath: src2, toPath: dest2)
    print("Success")
} catch {
    print("Error: \(error)")
}
