# Symbiotic

Symbiotic is a pet game for iPhone and iPad. You adopt Bubble, a soft jelly creature, and look after it on a small island. The island, a meadow with a pond and a sky that follows your local time of day, is generated entirely in code, so there are no 3D models or texture files in the app. Bubble gets hungry, tired and bored over time, and you feed it, play with it, pet it and put it to bed.

## How it is built

- **Swift app** (`Symbiotic/`): SwiftUI for the screens and HUD, SwiftData for the saved creature. `Symbiotic/Engine/EngineView.swift` hosts the renderer in a `CAMetalLayer` and forwards touches; `Symbiotic/Game/GameModel.swift` turns what happens in the world into needs, points and haptics.
- **Rust engine** (`engine/`): draws the island and Bubble with wgpu on Metal. Its C API is `engine/include/symbiotic_engine.h`, which Swift sees through `Symbiotic/Engine/Symbiotic-Bridging-Header.h`.
- The Xcode target has a "Build engine" build phase that runs `engine/build-ios.sh`. It builds the engine with cargo for the device or the simulator and drops `libsymbiotic_engine.a` into `engine/target/xcode/`, where the app links it.

## Running it locally

1. Install Rust with rustup: `curl https://sh.rustup.rs -sSf | sh`
2. Open `Symbiotic.xcodeproj` in Xcode 27 or later.
3. Pick a device or simulator and build. The first build compiles the engine and takes a few minutes; later builds only rebuild what changed. The script adds the iOS Rust targets it needs on its own.

You can also build just the engine from the repo root with `engine/build-ios.sh`.

## TestFlight

`.github/workflows/ios-testflight.yml` archives the app on a macOS runner. Put `*u` in the subject (first line) of a commit message and push it to `main` (or to `rebuild/meadow-island` while the rebuild is being reviewed) to upload a new build to TestFlight. `*b` only builds, as a check. `.github/scripts/pre-build.sh` installs Rust on the runner and builds the engine before the archive starts. After an upload the workflow commits the new build number back to the branch.
