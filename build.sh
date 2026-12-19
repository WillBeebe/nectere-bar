#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="${1:-$HOME/Applications/NectereBar.app}"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nectere-bar-build.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

mkdir -p "$APP/Contents/MacOS"

# Build NectereKit as a standalone Swift module (Foundation/Darwin/CryptoKit only).
swiftc -O -parse-as-library \
  -module-name NectereKit \
  -emit-module -emit-module-path "$BUILD_DIR/NectereKit.swiftmodule" \
  -emit-library -static -o "$BUILD_DIR/libNectereKit.a" \
  "$DIR"/Sources/NectereKit/*.swift

swiftc -O -framework AppKit -framework SwiftUI \
  -I "$BUILD_DIR" -L "$BUILD_DIR" -lNectereKit \
  "$DIR"/Sources/NectereBar/*.swift \
  -o "$APP/Contents/MacOS/NectereBar"

cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"

echo "Built $APP ($(du -h "$APP/Contents/MacOS/NectereBar" | awk '{print $1}'))"
