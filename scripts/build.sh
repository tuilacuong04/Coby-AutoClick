#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/Payload/CobyAutoClickDemo.app"

rm -rf "$DIST_DIR" "$BUILD_DIR"
mkdir -p "$DIST_DIR" "$APP_DIR/Frameworks"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "Using iOS SDK: $SDK_PATH"

echo "==> Building CobyAutoClick.dylib (arm64, iOS 14.0+)"
xcrun --sdk iphoneos clang \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=14.0 \
  -fobjc-arc \
  -O2 \
  -Wall -Wextra -Wno-unused-parameter \
  -dynamiclib \
  -install_name "@rpath/CobyAutoClick.dylib" \
  -framework UIKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework QuartzCore \
  "$ROOT_DIR/dylib/CobyTouchSimulator.m" \
  "$ROOT_DIR/dylib/CobyAutoClickOverlay.m" \
  "$ROOT_DIR/dylib/CobyAutoClickEntry.m" \
  -o "$DIST_DIR/CobyAutoClick.dylib"

codesign --force --sign - "$DIST_DIR/CobyAutoClick.dylib"
file "$DIST_DIR/CobyAutoClick.dylib"

echo "==> Building CobyAutoClickDemo.app (arm64, iOS 14.0+)"
cp "$ROOT_DIR/demo/Info.plist" "$APP_DIR/Info.plist"
cp "$DIST_DIR/CobyAutoClick.dylib" "$APP_DIR/Frameworks/CobyAutoClick.dylib"

xcrun --sdk iphoneos clang \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=14.0 \
  -fobjc-arc \
  -O2 \
  -Wall -Wextra -Wno-unused-parameter \
  -framework UIKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework QuartzCore \
  -Wl,-rpath,@executable_path/Frameworks \
  -Wl,-needed_library,"$DIST_DIR/CobyAutoClick.dylib" \
  "$ROOT_DIR/demo/main.m" \
  "$ROOT_DIR/demo/AppDelegate.m" \
  "$ROOT_DIR/demo/DemoViewController.m" \
  -o "$APP_DIR/CobyAutoClickDemo"

codesign --force --sign - "$APP_DIR/CobyAutoClickDemo"

echo "==> Verifying LC_LOAD_DYLIB link"
otool -L "$APP_DIR/CobyAutoClickDemo" | tee /dev/stderr | grep -q "CobyAutoClick.dylib"

echo "==> Packaging CobyAutoClickDemo.ipa"
(cd "$BUILD_DIR" && zip -qr "$DIST_DIR/CobyAutoClickDemo.ipa" Payload)

ls -lh "$DIST_DIR"
echo "Done! Outputs in $DIST_DIR"
