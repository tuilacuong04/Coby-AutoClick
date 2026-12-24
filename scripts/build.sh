#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/Payload/CobyAutoClickDemo.app"

rm -rf "$DIST_DIR" "$BUILD_DIR"
mkdir -p "$DIST_DIR" "$APP_DIR"

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  SDK_PATH="${IOS_SDK_PATH:-$(xcrun --sdk iphoneos --show-sdk-path)}"
  CC_CMD=(xcrun --sdk iphoneos clang -arch arm64)
  EXTRA_LD_FLAGS=()
else
  SDK_PATH="${IOS_SDK_PATH:-/tmp/ios-sdk/iPhoneOS16.5.sdk}"
  if [[ ! -d "$SDK_PATH" ]]; then
    echo "Error: iOS SDK not found at $SDK_PATH (set IOS_SDK_PATH)" >&2
    exit 1
  fi
  CC_CMD=(clang --target=arm64-apple-ios14.0 -fuse-ld=lld)
  EXTRA_LD_FLAGS=(-Wl,-platform_version,ios,14.0.0,16.5 -Wl,-adhoc_codesign)
fi

echo "Host OS: $OS_NAME"
echo "Using iOS SDK: $SDK_PATH"

COMMON_FLAGS=(
  -isysroot "$SDK_PATH"
  -miphoneos-version-min=14.0
  -fobjc-arc
  -O2
  -Wall -Wextra -Wno-unused-parameter
  -framework UIKit
  -framework Foundation
  -framework CoreGraphics
  -framework QuartzCore
)

echo "==> Building CobyAutoClick.dylib (arm64, iOS 14.0+)"
"${CC_CMD[@]}" \
  "${COMMON_FLAGS[@]}" \
  "${EXTRA_LD_FLAGS[@]+"${EXTRA_LD_FLAGS[@]}"}" \
  -dynamiclib \
  -install_name "@rpath/CobyAutoClick.dylib" \
  "$ROOT_DIR/dylib/CobyTouchSimulator.m" \
  "$ROOT_DIR/dylib/CobyAutoClickOverlay.m" \
  "$ROOT_DIR/dylib/CobyAutoClickEntry.m" \
  -o "$DIST_DIR/CobyAutoClick.dylib"

if [[ "$OS_NAME" == "Darwin" ]]; then
  codesign --force --sign - "$DIST_DIR/CobyAutoClick.dylib"
fi
file "$DIST_DIR/CobyAutoClick.dylib"

echo "==> Building CobyAutoClickDemo.app (arm64, iOS 14.0+, UIScene lifecycle)"
cp "$ROOT_DIR/demo/Info.plist" "$APP_DIR/Info.plist"

# Compile the overlay + touch engine directly into the Demo app binary
# so ESign/KSign never hit dyld re-signing issues on the demo IPA.
"${CC_CMD[@]}" \
  "${COMMON_FLAGS[@]}" \
  "${EXTRA_LD_FLAGS[@]+"${EXTRA_LD_FLAGS[@]}"}" \
  -I"$ROOT_DIR/dylib" \
  "$ROOT_DIR/dylib/CobyTouchSimulator.m" \
  "$ROOT_DIR/dylib/CobyAutoClickOverlay.m" \
  "$ROOT_DIR/dylib/CobyAutoClickEntry.m" \
  "$ROOT_DIR/demo/main.m" \
  "$ROOT_DIR/demo/AppDelegate.m" \
  "$ROOT_DIR/demo/SceneDelegate.m" \
  "$ROOT_DIR/demo/DemoViewController.m" \
  -o "$APP_DIR/CobyAutoClickDemo"

if [[ "$OS_NAME" == "Darwin" ]]; then
  codesign --force --sign - "$APP_DIR/CobyAutoClickDemo"
fi
file "$APP_DIR/CobyAutoClickDemo"

echo "==> Packaging CobyAutoClickDemo.ipa"
(cd "$BUILD_DIR" && zip -qr "$DIST_DIR/CobyAutoClickDemo.ipa" Payload)

echo "==> Packaging CobyAutoClick-Package.zip (for direct iOS Safari download)"
(cd "$DIST_DIR" && zip -q "CobyAutoClick-Package.zip" CobyAutoClickDemo.ipa CobyAutoClick.dylib)

ls -lh "$DIST_DIR"
echo "Done! Outputs in $DIST_DIR"
