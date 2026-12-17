#!/usr/bin/env bash
# DEVELOPMENT ONLY. Installs the fan-control helper as a classic LaunchDaemon,
# bypassing SMAppService. Use it when macOS refuses to start the helper of an
# ad-hoc signed build. Release builds should use the in-app "Install Helper".
#
#   sudo scripts/install-helper-dev.sh install [path/to/MacFan.app]
#   sudo scripts/install-helper-dev.sh uninstall
set -euo pipefail

LABEL="io.github.richardborrmann-pixel.MacFanAdaptive.helper"
DEST="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
ACTION="${1:-install}"
APP="${2:-build/MacFan.app}"
CLIENTHASH="/Library/PrivilegedHelperTools/io.github.richardborrmann-pixel.MacFanAdaptive.clienthash"

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo." >&2
  exit 1
fi


case "$ACTION" in
  install)
    if [[ "$(uname -m)" != x86_64 || "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == 1 || "$(sysctl -n hw.model)" != iMacPro1,1 ]]; then
      echo "Helper installation is restricted to native iMacPro1,1." >&2; exit 1
    fi
    [[ -f "$APP/Contents/MacOS/macfan-helper" ]] || { echo "Helper not included." >&2; exit 1; }
    [[ "$(lipo -archs "$APP/Contents/MacOS/macfan-helper")" == x86_64 ]] || exit 1
    /usr/bin/codesign --verify --deep --strict "$APP"

    HASH=$(/usr/bin/codesign -dv --verbose=4 "$APP" 2>&1 \
      | /usr/bin/sed -n 's/^CDHash=//p')

    if [[ ! "$HASH" =~ ^[0-9a-f]{40}$ ]]; then
      echo "Invalid MacFan CDHash." >&2
      exit 1
    fi

    /usr/bin/codesign --verify --strict \
      -R="identifier \"io.github.richardborrmann-pixel.MacFanAdaptive\" and cdhash H\"$HASH\"" \
      "$APP"

    launchctl bootout "system/$LABEL" 2>/dev/null || true

    /usr/bin/install -d -m 755 -o root -g wheel /Library/PrivilegedHelperTools

    TMPHASH=$(/usr/bin/mktemp /Library/PrivilegedHelperTools/.macfan-hash.XXXXXX)
    trap 'rm -f "$TMPHASH"' EXIT

    printf '%s\n' "$HASH" > "$TMPHASH"
    chown root:wheel "$TMPHASH"
    chmod 600 "$TMPHASH"
    mv -f "$TMPHASH" "$CLIENTHASH"

    echo "Authorized MacFan CDHash: $HASH"
    install -m 755 -o root -g wheel "$APP/Contents/MacOS/macfan-helper" "$DEST"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>Program</key><string>$DEST</string>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>MachServices</key><dict><key>$LABEL</key><true/></dict>
</dict>
</plist>
EOF
    chown root:wheel "$PLIST"
    chmod 644 "$PLIST"
    launchctl bootstrap system "$PLIST"
    echo "✓ Helper installed. Reopen MacFan."
    ;;
  uninstall)
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    rm -f "$DEST" "$PLIST" "$CLIENTHASH"
    echo "✓ Helper removed. Fans are back under macOS control."
    ;;
  *)
    echo "usage: sudo $0 install|uninstall [MacFan.app]" >&2
    exit 64
    ;;
esac
