import Foundation
import ModelIO
import SceneKit

func splitUSDZ(inputPath: String, outputDir: String) {
    let fileURL = URL(fileURLWithPath: inputPath)
    let asset = MDLAsset(url: fileURL)
    
    let fm = FileManager.default
    try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
    
    // Most USDZ files have a single "scene" root.
    var sourceObjects: [MDLObject] = []
    for i in 0..<asset.count {
        let obj = asset.object(at: i)
        if obj.name.lowercased().contains("scene") || obj.name.lowercased().contains("geom") {
            for j in 0..<obj.children.count {
                sourceObjects.append(obj.children[j])
            }
        } else {
            sourceObjects.append(obj)
        }
    }
    
    print("Found \(sourceObjects.count) candidate nodes in \(inputPath)")
    
    for obj in sourceObjects {
        let name = obj.name.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        let outPath = "\(outputDir)/\(name).usdz"
        
        // Skip utility nodes
        let lowerName = name.lowercased()
        if lowerName.contains("sphere") || lowerName.contains("sky") || lowerName.contains("backdrop") || 
           lowerName.contains("env") || lowerName.contains("bg") || lowerName.contains("light") || lowerName.contains("stage") {
            print("Skipping utility node: \(name)")
            continue
        }
        
        let newAsset = MDLAsset()
        newAsset.add(obj)
        
        do {
            try newAsset.export(to: URL(fileURLWithPath: outPath))
            print("Exported: \(outPath)")
        } catch {
            print("Failed to export \(name): \(error)")
        }
    }
}

let args = CommandLine.arguments
if args.count < 3 {
    print("Usage: swift split_usdz.swift <input.usdz> <output_dir>")
} else {
    splitUSDZ(inputPath: args[1], outputDir: args[2])
}
