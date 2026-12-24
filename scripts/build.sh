#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/Payload/CobyAutoClickDemo.app"

rm -rf "$DIST_DIR" "$BUILD_DIR"
mkdir -p "$DIST_DIR" "$APP_DIR/Frameworks"

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  SDK_PATH="${IOS_SDK_PATH:-$(xcrun --sdk iphoneos --show-sdk-path)}"
  CC_CMD=(xcrun --sdk iphoneos clang -arch arm64)
  EXTRA_LD_FLAGS=()
  NEEDED_DYLIB_FLAG=(-Wl,-needed_library,"$DIST_DIR/CobyAutoClick.dylib")
else
  SDK_PATH="${IOS_SDK_PATH:-/tmp/ios-sdk/iPhoneOS16.5.sdk}"
  if [[ ! -d "$SDK_PATH" ]]; then
    echo "Error: iOS SDK not found at $SDK_PATH (set IOS_SDK_PATH)" >&2
    exit 1
  fi
  CC_CMD=(clang --target=arm64-apple-ios14.0 -fuse-ld=lld)
  EXTRA_LD_FLAGS=(-Wl,-platform_version,ios,14.0.0,16.5 -Wl,-adhoc_codesign)
  NEEDED_DYLIB_FLAG=(-Wl,-needed_library,"$DIST_DIR/CobyAutoClick.dylib")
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

echo "==> Building CobyAutoClickDemo.app (arm64, iOS 14.0+)"
cp "$ROOT_DIR/demo/Info.plist" "$APP_DIR/Info.plist"
cp "$DIST_DIR/CobyAutoClick.dylib" "$APP_DIR/Frameworks/CobyAutoClick.dylib"

"${CC_CMD[@]}" \
  "${COMMON_FLAGS[@]}" \
  "${EXTRA_LD_FLAGS[@]+"${EXTRA_LD_FLAGS[@]}"}" \
  -Wl,-rpath,@executable_path/Frameworks \
  "${NEEDED_DYLIB_FLAG[@]}" \
  "$ROOT_DIR/demo/main.m" \
  "$ROOT_DIR/demo/AppDelegate.m" \
  "$ROOT_DIR/demo/DemoViewController.m" \
  -o "$APP_DIR/CobyAutoClickDemo"

if [[ "$OS_NAME" == "Darwin" ]]; then
  codesign --force --sign - "$APP_DIR/CobyAutoClickDemo"
fi
file "$APP_DIR/CobyAutoClickDemo"

echo "==> Verifying LC_LOAD_DYLIB link"
if command -v otool >/dev/null 2>&1; then
  DYLIBS="$(otool -L "$APP_DIR/CobyAutoClickDemo")"
  echo "$DYLIBS"
  echo "$DYLIBS" | grep -q "CobyAutoClick.dylib"
elif command -v llvm-objdump >/dev/null 2>&1; then
  DYLIBS="$(llvm-objdump --macho --dylibs-used "$APP_DIR/CobyAutoClickDemo")"
  echo "$DYLIBS"
  echo "$DYLIBS" | grep -q "CobyAutoClick.dylib"
elif command -v llvm-objdump-18 >/dev/null 2>&1; then
  DYLIBS="$(llvm-objdump-18 --macho --dylibs-used "$APP_DIR/CobyAutoClickDemo")"
  echo "$DYLIBS"
  echo "$DYLIBS" | grep -q "CobyAutoClick.dylib"
else
  strings "$APP_DIR/CobyAutoClickDemo" > "$BUILD_DIR/binary_strings.txt"
  grep -q "@rpath/CobyAutoClick.dylib" "$BUILD_DIR/binary_strings.txt"
  echo "Verified @rpath/CobyAutoClick.dylib in binary load commands."
fi

echo "==> Packaging CobyAutoClickDemo.ipa"
(cd "$BUILD_DIR" && zip -qr "$DIST_DIR/CobyAutoClickDemo.ipa" Payload)

echo "==> Packaging CobyAutoClick-Package.zip (for direct iOS Safari download)"
(cd "$DIST_DIR" && zip -q "CobyAutoClick-Package.zip" CobyAutoClickDemo.ipa CobyAutoClick.dylib)

ls -lh "$DIST_DIR"
echo "Done! Outputs in $DIST_DIR"
