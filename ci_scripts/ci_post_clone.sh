#!/bin/bash
# Xcode Cloud runs this right after it clones the repo. Its Macs have no Rust, and the app's
# "Build engine" phase (engine/build-ios.sh) needs cargo, so install Rust and build the engine
# here. The same steps as .github/scripts/pre-build.sh, which does this on GitHub's Macs.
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

repo="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
unset SDKROOT MACOSX_DEPLOYMENT_TARGET
export IPHONEOS_DEPLOYMENT_TARGET=26.0
export CARGO_TARGET_DIR="$repo/engine/target"
cargo build --manifest-path "$repo/engine/Cargo.toml" --lib --target aarch64-apple-ios --release
