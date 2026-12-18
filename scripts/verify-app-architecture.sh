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
INFO="$APP/Contents/Info.plist"

check_setting() {
  local key="$1"
  local expected="$2"
  local actual
  actual="$(/usr/libexec/PlistBuddy -c "Print :$key" "$INFO")" || {
    echo "ERROR: Missing setting $key" >&2
    exit 1
  }
  [[ "$actual" == "$expected" ]] || {
    echo "ERROR: Unexpected value for $key: $actual" >&2
    exit 1
  }
}

if [[ "$ARCH" == arm64 ]]; then
  check_setting SUFeedURL "https://raw.githubusercontent.com/richardborrmann-pixel/MacFan-Adaptive/main/updates/appcast-arm64.xml"
  check_setting SUPublicEDKey "Qq4uM66qUSNPcNZP0pSENZM2MDF9bnqDyz4eqLovcNs="
  check_setting SURequireSignedFeed true
  check_setting SURequireFeedBundleIdentifier true
  check_setting SUVerifyUpdateBeforeExtraction true
  check_setting SUSignedFeedFailureExpirationInterval 0
  check_setting SUAllowsPackageUpdates false
  check_setting SUEnableSystemProfiling false
  check_setting SUEnableAutomaticChecks false
  check_setting SUScheduledCheckInterval 86400
  check_setting SUAutomaticallyUpdate false
  check_setting SUAllowsAutomaticUpdates false
  echo "PASS: MacFan Adaptive signed update configuration"
else
  for key in SUFeedURL SUPublicEDKey; do
    if /usr/libexec/PlistBuddy -c "Print :$key" "$INFO" >/dev/null 2>&1; then
      echo "ERROR: Sparkle update setting not allowed on Intel: $key" >&2
      exit 1
    fi
  done
  echo "PASS: Intel Sparkle update configuration disabled"
fi
# Sparkle is a vendor framework and may be universal; it must support this architecture.
for binary in "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle" "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate"; do
  lipo -verify_arch "$ARCH" "$binary"
done
codesign --verify --deep --strict "$APP"
echo "PASS: $ARCH app architecture and signature"
