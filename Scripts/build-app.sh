#!/bin/bash
# Builds build/WebBlocker.app using only the Swift toolchain of the Xcode
# Command Line Tools (`swift build`), then signs it (ad-hoc by default).
#
# Environment variables:
#   CONFIGURATION  release (default) or debug
#   ARCHS          e.g. "arm64 x86_64" for a universal build (default: this Mac's architecture)
#   SIGN_IDENTITY  codesign identity, e.g. "Developer ID Application: …" (default: "-", ad-hoc)
#   OUTPUT_DIR     where to put the app (default: ./build)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIGURATION="${CONFIGURATION:-release}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT/build}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="$OUTPUT_DIR/WebBlocker.app"
HELPER_NAME="com.webblocker.daemon"

SWIFT_FLAGS=(-c "$CONFIGURATION")
for arch in ${ARCHS:-}; do
  SWIFT_FLAGS+=(--arch "$arch")
done

echo "==> Building ($CONFIGURATION${ARCHS:+, $ARCHS})"
swift build "${SWIFT_FLAGS[@]}" --product webblockerd
swift build "${SWIFT_FLAGS[@]}" --product WebBlocker
BIN_DIR="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Helper"
cp "$BIN_DIR/WebBlocker" "$APP/Contents/MacOS/WebBlocker"
cp "$BIN_DIR/webblockerd" "$APP/Contents/Resources/Helper/$HELPER_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> Signing (identity: $SIGN_IDENTITY)"
SIGN_FLAGS=(--force --sign "$SIGN_IDENTITY")
if [ "$SIGN_IDENTITY" != "-" ]; then
  # Hardened runtime and a secure timestamp are required for notarization.
  SIGN_FLAGS+=(--options runtime --timestamp)
fi
codesign "${SIGN_FLAGS[@]}" --identifier "$HELPER_NAME" "$APP/Contents/Resources/Helper/$HELPER_NAME"
codesign "${SIGN_FLAGS[@]}" "$APP"
codesign --verify --strict "$APP"

echo "==> Done: $APP"
