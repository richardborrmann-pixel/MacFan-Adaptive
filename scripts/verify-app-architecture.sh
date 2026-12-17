#!/usr/bin/env bash
set -euo pipefail
APP="${1:?App path required}"
ARCH="${2:?Architecture required}"
case "$ARCH" in arm64|x86_64) ;; *) exit 1;; esac
MAIN="$APP/Contents/MacOS/MacFan"
HELPER="$APP/Contents/MacOS/macfan-helper"
PLIST="$APP/Contents/Library/LaunchDaemons/io.github.richardborrmann-pixel.MacFanAdaptive.helper.plist"
[[ "$(lipo -archs "$MAIN")" == "$ARCH" ]]
[[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")" == "io.github.richardborrmann-pixel.MacFanAdaptive" ]]
if [[ "$ARCH" == arm64 ]]; then
  [[ ! -e "$HELPER" && ! -L "$HELPER" && ! -e "$PLIST" && ! -L "$PLIST" ]]
  [[ -z "$(find "$APP" -iname '*macfan-helper*' -o -iname '*MacFan.helper*')" ]]
  echo "PASS: ARM64 package contains no MacFan fan-control helper"
else
  [[ -f "$PLIST" && "$(lipo -archs "$HELPER")" == x86_64 ]]
  echo "PASS: Intel helper and daemon plist present"
fi
for key in SUFeedURL SUPublicEDKey; do
  if /usr/libexec/PlistBuddy -c "Print :$key" "$APP/Contents/Info.plist" >/dev/null 2>&1; then
    echo "Unexpected upstream update setting: $key" >&2; exit 1
  fi
done
# Sparkle is a vendor framework and may be universal; it must support this architecture.
for binary in "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle" "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate"; do
  lipo -verify_arch "$ARCH" "$binary"
done
codesign --verify --deep --strict "$APP"
echo "PASS: $ARCH app architecture and signature"
