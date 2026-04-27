import Foundation
import RealityKit

let path = "Resources/Tropical_Plants_Pack_M02P.usdz"
let url = URL(fileURLWithPath: path)

do {
    let entity = try Entity.load(contentsOf: url)
    func printHierarchy(_ e: Entity, depth: Int = 0) {
        let indent = String(repeating: "  ", count: depth)
        print("\(indent)- \(e.name)")
        for child in e.children {
            printHierarchy(child, depth: depth + 1)
        }
    }
    printHierarchy(entity)
} catch {
    print("Failed: \(error)")
}
