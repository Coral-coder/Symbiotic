import SwiftUI
import RealityKit
import Combine

struct RealityHabitatView: UIViewRepresentable {
    @ObservedObject var manager: RealitySceneManager
    
    func makeCoordinator() -> Coordinator {
        Coordinator(manager: manager)
    }
    
    func makeUIView(context: Context) -> ARView {
        let arView = manager.arView
        
        // Add Pan Gesture for Rotation
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        arView.addGestureRecognizer(panGesture)
        
        // Add Pinch Gesture for Zoom
        let pinchGesture = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        arView.addGestureRecognizer(pinchGesture)
        
        return arView
    }
    
    func updateUIView(_ uiView: ARView, context: Context) {}
    
    class Coordinator: NSObject {
        var manager: RealitySceneManager
        
        private var lastRotationX: Float = 0
        private var lastRotationY: Float = 0
        private var lastDistance: Float = 12
        
        init(manager: RealitySceneManager) {
            self.manager = manager
        }
        
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view)
            
            // Adjust sensitivity
            let sensitivity: Float = 0.005
            let rotationX = Float(translation.y) * sensitivity + lastRotationX
            let rotationY = -Float(translation.x) * sensitivity + lastRotationY
            
            // Limit vertical rotation (clamping)
            let clampedX = max(-Float.pi/3, min(Float.pi/4, rotationX))
            
            // Apply to pivot (using quat for smooth 3D rotation)
            let xQuat = simd_quatf(angle: clampedX, axis: [1, 0, 0])
            let yQuat = simd_quatf(angle: rotationY, axis: [0, 1, 0])
            manager.cameraPivot.orientation = yQuat * xQuat
            
            if gesture.state == .ended {
                lastRotationX = clampedX
                lastRotationY = rotationY
            }
        }
        
        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            let scale = Float(gesture.scale)
            let newDistance = lastDistance / scale
            
            // Zoom limits
            let clampedDistance = max(3.0, min(25.0, newDistance))
            manager.camera.position.z = clampedDistance
            
            if gesture.state == .ended {
                lastDistance = clampedDistance
            }
        }
    }
}
