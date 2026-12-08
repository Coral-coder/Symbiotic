import SwiftUI
import UIKit

/// Puts the engine's view into SwiftUI. The island follows the active creature's world seed.
struct EngineContainer: UIViewRepresentable {
    let creature: Creature?
    let model: GameModel

    func makeUIView(context: Context) -> EngineView {
        let view = EngineView(quality: GameModel.preferredQuality, seed: model.worldSeed(for: creature))
        model.attach(view)
        return view
    }

    func updateUIView(_ uiView: EngineView, context: Context) {
        uiView.setWorld(seed: model.worldSeed(for: creature))
    }

    static func dismantleUIView(_ uiView: EngineView, coordinator: ()) {
        uiView.shutdown()
    }
}
