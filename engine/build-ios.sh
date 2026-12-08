#!/bin/bash
# Builds the Rust engine (libsymbiotic_engine.a) for the platform Xcode is building and puts it
# where the app target's LIBRARY_SEARCH_PATHS look:
#   $SRCROOT/engine/target/xcode/${CONFIGURATION}${EFFECTIVE_PLATFORM_NAME}/libsymbiotic_engine.a
# Run by the "Build engine" build phase. It can also be run by hand from the repo root, in which
# case it builds for iphoneos.
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"

SRCROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
PLATFORM_NAME="${PLATFORM_NAME:-iphoneos}"
CONFIGURATION="${CONFIGURATION:-Release}"
EFFECTIVE_PLATFORM_NAME="${EFFECTIVE_PLATFORM_NAME:--$PLATFORM_NAME}"
ARCHS="${ARCHS:-arm64}"

if ! command -v cargo > /dev/null 2>&1; then
  echo "error: cargo not found. Install Rust with rustup (https://rustup.rs), then build again." >&2
  exit 1
fi

case "$PLATFORM_NAME" in
  iphoneos)
    targets="aarch64-apple-ios"
    ;;
  iphonesimulator)
    targets=""
    case " $ARCHS " in *" arm64 "*) targets="aarch64-apple-ios-sim" ;; esac
    case " $ARCHS " in *" x86_64 "*) targets="$targets x86_64-apple-ios" ;; esac
    if [ -z "${targets// /}" ]; then targets="aarch64-apple-ios-sim"; fi
    ;;
  *)
    echo "error: build-ios.sh can't build the engine for platform '$PLATFORM_NAME'" >&2
    exit 1
    ;;
esac

# Xcode's environment is set up for the app, not for cargo. SDKROOT points at the iOS SDK, which
# breaks the host (macOS) build scripts cargo compiles along the way, so drop it and let rustc and
# cc find each SDK with xcrun. Deployment targets for other platforms confuse cc as well.
unset SDKROOT MACOSX_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET WATCHOS_DEPLOYMENT_TARGET \
  XROS_DEPLOYMENT_TARGET DRIVERKIT_DEPLOYMENT_TARGET
export IPHONEOS_DEPLOYMENT_TARGET=26.0
export CARGO_TARGET_DIR="$SRCROOT/engine/target"

if command -v rustup > /dev/null 2>&1; then
  installed=$(rustup target list --installed)
  for t in $targets; do
    if ! printf '%s\n' "$installed" | grep -qx "$t"; then
      echo "Adding Rust target $t"
      rustup target add "$t"
    fi
  done
fi

# Always a release build: the engine is heavy and a debug build would crawl even in Debug.
libs=""
for t in $targets; do
  echo "Building the engine for $t"
  cargo build --manifest-path "$SRCROOT/engine/Cargo.toml" --lib --target "$t" --release
  libs="$libs $CARGO_TARGET_DIR/$t/release/libsymbiotic_engine.a"
done

out_dir="$CARGO_TARGET_DIR/xcode/${CONFIGURATION}${EFFECTIVE_PLATFORM_NAME}"
out="$out_dir/libsymbiotic_engine.a"
mkdir -p "$out_dir"

set -- $libs
lipo_out=""
if [ "$#" -eq 1 ]; then
  staged="$1"
else
  lipo_out="$out_dir/libsymbiotic_engine.lipo.a"
  lipo -create "$@" -output "$lipo_out"
  staged="$lipo_out"
fi

# Copy only when it changed, so Xcode doesn't relink the app on every build.
if ! cmp -s "$staged" "$out"; then
  cp -f "$staged" "$out"
  echo "Engine library updated: $out"
else
  echo "Engine library unchanged: $out"
fi
if [ -n "$lipo_out" ]; then rm -f "$lipo_out"; fi
