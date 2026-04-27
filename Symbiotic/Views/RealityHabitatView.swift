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
        
        // Add Pan Gesture for Rotation (1 finger)
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        panGesture.minimumNumberOfTouches = 1
        panGesture.maximumNumberOfTouches = 1
        arView.addGestureRecognizer(panGesture)
        
        // Add Translate Gesture (2 fingers)
        let translateGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTranslate(_:)))
        translateGesture.minimumNumberOfTouches = 2
        translateGesture.maximumNumberOfTouches = 2
        arView.addGestureRecognizer(translateGesture)
        
        // Add Pinch Gesture for Zoom
        let pinchGesture = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        arView.addGestureRecognizer(pinchGesture)
        
        // Initialize PiP
        PiPManager.shared.setupPiP(with: arView)
        
        return arView
    }
    
    func updateUIView(_ uiView: ARView, context: Context) {}
    
    class Coordinator: NSObject {
        var manager: RealitySceneManager
        
        private var lastRotationX: Float = 0
        private var lastRotationY: Float = 0
        private var lastDistance: Float = 12
        private var lastPivotPosition: SIMD3<Float> = .zero
        
        init(manager: RealitySceneManager) {
            self.manager = manager
        }
        
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view)
            
            // Adjust sensitivity
            let sensitivity: Float = 0.005
            let rotationX = Float(translation.y) * sensitivity + lastRotationX
            let rotationY = -Float(translation.x) * sensitivity + lastRotationY
            
            // Clamp vertical: Negative values tilt the camera UP.
            // Allowing tilt all the way to ground level and slightly beyond for low-profile shots.
            let clampedX = max(-Float.pi / 2.05, min(0.3, rotationX))
            
            // Apply to pivot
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
            
            // Zoom limits — 1.2m allows Bubbles to fill the frame (Macro Zoom)
            let clampedDistance = max(1.2, min(500.0, newDistance))
            manager.camera.position.z = clampedDistance
            
            if gesture.state == .ended {
                lastDistance = clampedDistance
            }
        }
        
        @objc func handleTranslate(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view)
            
            // Adjust sensitivity
            let sensitivity: Float = 0.02
            
            // Calculate movement relative to camera orientation
            let cameraOrientation = manager.cameraPivot.orientation
            let right = cameraOrientation.act([1, 0, 0])
            let up = cameraOrientation.act([0, 1, 0])
            
            let delta = (right * -Float(translation.x) * sensitivity) + (up * Float(translation.y) * sensitivity)
            let newPos = lastPivotPosition + delta
            
            // Never drag the pivot below ground level
            manager.cameraPivot.position = SIMD3<Float>(newPos.x, max(0.0, newPos.y), newPos.z)
            
            if gesture.state == .ended {
                lastPivotPosition = manager.cameraPivot.position
            }
        }
    }
}
