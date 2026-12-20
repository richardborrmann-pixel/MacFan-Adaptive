#!/usr/bin/env bash
# Builds build/MacFan.app from the Swift package, with its debug symbols in build/dSYMs.
#
#   scripts/build-app.sh                       # release, this Mac's architecture, ad-hoc signed
#   MACFAN_ARCH=arm64 scripts/build-app.sh      # native Apple Silicon
#   MACFAN_ARCH=x86_64 scripts/build-app.sh     # native Intel
#   CONFIG=debug scripts/build-app.sh
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" scripts/build-app.sh
#
# Version: MACFAN_VERSION, else version.txt. Build number: MACFAN_BUILD, else 7.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-release}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="${MACFAN_VERSION:-$(tr -d '[:space:]' < "$ROOT/version.txt")}"
BUILD="${MACFAN_BUILD:-7}"
APP="$ROOT/build/MacFan.app"
HELPER_ID="io.github.richardborrmann-pixel.MacFanAdaptive.helper"

cd "$ROOT"

if [[ "${UNIVERSAL:-0}" != "0" ]]; then
  echo "Universal builds retired; select a native architecture." >&2; exit 1
fi
HOST_ARCH="$(uname -m)"
ARCH="${MACFAN_ARCH:-$HOST_ARCH}"
case "$ARCH" in arm64|x86_64) ;; *) echo "Unsupported architecture: $ARCH" >&2; exit 1;; esac
if [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == 1 ]]; then
  echo "Build outside Rosetta." >&2; exit 1
fi
if [[ "$ARCH" != "$HOST_ARCH" ]]; then
  echo "Cross-compiling: $HOST_ARCH -> $ARCH"
fi
swift_build() { swift build -c "$CONFIG" --arch "$ARCH" "$@"; }

BINARIES=(MacFan)
echo "▸ Building MacFan $VERSION ($BUILD), $CONFIG, $ARCH"
swift_build --product MacFan
if [[ "$ARCH" == x86_64 ]]; then
  swift_build --product macfan-helper
  BINARIES+=(macfan-helper)
fi
BIN="$(swift_build --show-bin-path)"

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
for binary in "${BINARIES[@]}"; do
  cp "$BIN/$binary" "$APP/Contents/MacOS/$binary"
  [[ "$(lipo -archs "$APP/Contents/MacOS/$binary")" == "$ARCH" ]] || { echo "Wrong architecture: $binary" >&2; exit 1; }
done
# Symbols are over half of each binary. Keep them in dSYMs next to the app (releases
# attach them, for reading crash reports), and ship the binaries without.
DSYMS="$ROOT/build/dSYMs"
rm -rf "$DSYMS"
mkdir -p "$DSYMS"
for binary in "${BINARIES[@]}"; do
  dsymutil "$APP/Contents/MacOS/$binary" -o "$DSYMS/$binary.dSYM"
  strip -x -S "$APP/Contents/MacOS/$binary"
done
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ "$ARCH" == x86_64 ]]; then
  mkdir -p "$APP/Contents/Library/LaunchDaemons"
  cp "Resources/$HELPER_ID.plist" "$APP/Contents/Library/LaunchDaemons/"
fi
# Only allow the dedicated MacFan Adaptive ARM64 update infrastructure.
PLIST="$APP/Contents/Info.plist"

if [[ "$ARCH" == arm64 ]]; then
  EXPECTED_FEED="https://raw.githubusercontent.com/richardborrmann-pixel/MacFan-Adaptive/main/updates/appcast-arm64.xml"
  EXPECTED_KEY="Qq4uM66qUSNPcNZP0pSENZM2MDF9bnqDyz4eqLovcNs="

  ACTUAL_FEED="$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$PLIST")"
  ACTUAL_KEY="$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$PLIST")"

  [[ "$ACTUAL_FEED" == "$EXPECTED_FEED" ]] || {
    echo "ERROR: Unexpected Sparkle feed URL" >&2
    exit 1
  }

  [[ "$ACTUAL_KEY" == "$EXPECTED_KEY" ]] || {
    echo "ERROR: Unexpected Sparkle public key" >&2
    exit 1
  }

  echo "PASS: MacFan Adaptive ARM64 update identity"
else
  for key in SUFeedURL SUPublicEDKey SUScheduledCheckInterval; do
    if /usr/libexec/PlistBuddy -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
      /usr/libexec/PlistBuddy -c "Delete :$key" "$PLIST"
    fi
  done
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/MadidiProjectLogo.png "$APP/Contents/Resources/MadidiProjectLogo.png"
cp Resources/SelvaProgress.png "$APP/Contents/Resources/SelvaProgress.png"
for motif in SelvaHummingbird SelvaMorpho SelvaOrchid; do
  cp "Resources/$motif.png" "$APP/Contents/Resources/$motif.png"
done
ditto Resources/Licenses "$APP/Contents/Resources/Licenses"
for localization in Resources/Localization/*.lproj; do
  ditto "$localization" "$APP/Contents/Resources/$(basename "$localization")"
done
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"

echo "▸ Embedding Sparkle"
SPARKLE_SOURCE="$(find .build/artifacts -type d -name Sparkle.framework -path '*macos-*' | head -n 1)"
[[ -n "$SPARKLE_SOURCE" ]] || { echo "Sparkle.framework not found; run swift build first" >&2; exit 1; }
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$SPARKLE_SOURCE" "$SPARKLE"
# MacFan isn't sandboxed, so Sparkle's XPC services aren't needed.
rm -rf "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/XPCServices"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/MacFan" 2>/dev/null || true

echo "▸ Signing with identity: $SIGN_IDENTITY"
# Hardened runtime is required for notarization, but with an ad-hoc signature its
# library validation would refuse to load Sparkle. So: Developer ID builds only.
SIGN_FLAGS=(--force --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  SIGN_FLAGS+=(--options runtime --timestamp)
fi
# Inside-out: nested code first, the bundle last.
codesign "${SIGN_FLAGS[@]}" "$SPARKLE/Versions/B/Autoupdate"
codesign "${SIGN_FLAGS[@]}" "$SPARKLE/Versions/B/Updater.app"
codesign "${SIGN_FLAGS[@]}" "$SPARKLE"
if [[ "$ARCH" == x86_64 ]]; then
  codesign "${SIGN_FLAGS[@]}" --identifier "$HELPER_ID" "$APP/Contents/MacOS/macfan-helper"
fi
codesign "${SIGN_FLAGS[@]}" "$APP"
codesign --verify --deep --strict "$APP"

bash "$ROOT/scripts/verify-app-architecture.sh" "$APP" "$ARCH"
echo "✓ $APP"
