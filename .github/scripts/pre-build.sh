#!/bin/bash
# App-specific preparation for the iOS TestFlight workflow. It runs in the project folder on the
# macOS runner after Xcode is selected and before the archive. It installs Rust if the runner has
# none, adds the iOS target and builds the engine once, so a Rust failure shows up here with a
# clear log instead of deep inside the xcodebuild log. The Xcode "Build engine" phase then finds
# the build already done.
set -euo pipefail

if ! command -v cargo > /dev/null 2>&1 && [ ! -x "$HOME/.cargo/bin/cargo" ]; then
  echo "Installing Rust"
  curl https://sh.rustup.rs -sSf | sh -s -- -y --profile minimal --default-toolchain stable
fi
if [ -f "$HOME/.cargo/env" ]; then
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi
export PATH="$HOME/.cargo/bin:$PATH"

rustup target add aarch64-apple-ios
cargo --version
rustc --version

# Same environment the Xcode build phase uses (see engine/build-ios.sh).
unset SDKROOT MACOSX_DEPLOYMENT_TARGET
export IPHONEOS_DEPLOYMENT_TARGET=26.0
export CARGO_TARGET_DIR="$PWD/engine/target"
cargo build --manifest-path engine/Cargo.toml --lib --target aarch64-apple-ios --release

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$HOME/.cargo/bin" >> "$GITHUB_PATH"
fi
