import RealityKit
let positions: [SIMD3<Float>] = []
let indices: [UInt32] = []
let shape = try? ShapeResource.generateStaticMesh(positions: positions, faceIndices: indices)
