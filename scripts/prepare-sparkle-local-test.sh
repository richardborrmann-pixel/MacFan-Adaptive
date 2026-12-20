#!/usr/bin/env bash
# Creates isolated, locally signed test copies. No upload, no production key export.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[[ "$(uname -m)" == arm64 ]] || { echo 'Native Apple Silicon required.' >&2; exit 1; }
OLD_ZIP="${1:?Original Beta 2 ZIP required}"
[[ -f "$OLD_ZIP" && -f "$OLD_ZIP.sha256" ]]
(cd "$(dirname "$OLD_ZIP")" && shasum -a 256 -c "$(basename "$OLD_ZIP").sha256")
BASE="$ROOT/build/MacFan.app"
bash scripts/verify-app-architecture.sh "$BASE" arm64
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$BASE/Contents/Info.plist")" == 7 ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :MacFanAdaptiveReleaseTag' "$BASE/Contents/Info.plist")" == v0.7.0-adaptive-beta.3 ]]
TOOLS="$ROOT/.build/artifacts/sparkle/Sparkle/bin"
ACCOUNT="MacFan-Adaptive-LocalTest"
# -p only prints a public key; the separate test private key stays in the Keychain.
"$TOOLS/generate_keys" --account "$ACCOUNT"
PUBLIC="$("$TOOLS/generate_keys" --account "$ACCOUNT" -p)"
WORK="$ROOT/releases/sparkle-local-test-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$ROOT/releases"
mkdir "$WORK"
mkdir "$WORK/client" "$WORK/staging" "$WORK/feed"
mkdir "$WORK/staging/original-beta2"
ditto -x -k "$OLD_ZIP" "$WORK/staging/original-beta2"
OLD="$WORK/staging/original-beta2/MacFan.app"
bash scripts/verify-app-architecture.sh "$OLD" arm64
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OLD/Contents/Info.plist")" == 0.7.0 ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$OLD/Contents/Info.plist")" == 2 ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :MacFanAdaptiveReleaseTag' "$OLD/Contents/Info.plist")" == v0.7.0-adaptive-beta.2 ]]
echo "PASS: Original Beta 2 application verified."
for number in 2 3; do
  if [[ "$number" == 2 ]]; then dest="$WORK/client"; else dest="$WORK/staging"; fi
  APP="$dest/MacFan-Sparkle-Test.app"
  if [[ "$number" == 2 ]]; then
    ditto "$OLD" "$APP"
  else
    ditto "$BASE" "$APP"
  fi
  python3 - "$APP/Contents/Info.plist" "$number" "$PUBLIC" <<'PY'
import base64, plistlib, sys
from pathlib import Path
p = Path(sys.argv[1]); build = sys.argv[2]; key = sys.argv[3]
d = plistlib.loads(p.read_bytes())
assert len(base64.b64decode(key, validate=True)) == 32
assert key != d['SUPublicEDKey'], 'Test key must differ from production key'
d.update(CFBundleIdentifier='io.github.richardborrmann-pixel.MacFanAdaptive.SparkleTest',
         CFBundleName='MacFan Sparkle Test', CFBundleDisplayName='MacFan Adaptive Sparkle Test',
         CFBundleVersion=build, MacFanAdaptiveReleaseTag='v0.7.0-adaptive-beta.' + ('2' if build == '2' else '3'),
         SUFeedURL='http://localhost:8765/appcast-arm64.xml', SUPublicEDKey=key,
         NSAppTransportSecurity={'NSAllowsLocalNetworking': True})
p.write_bytes(plistlib.dumps(d, sort_keys=False))
PY
  # Only the outer bundle changed. Nested code is unchanged and already signed.
  codesign --force --sign - "$APP"
  codesign --verify --deep --strict "$APP"
  [[ "$(lipo -archs "$APP/Contents/MacOS/MacFan")" == arm64 ]]
  [[ -z "$(find "$APP" -iname '*macfan-helper*' -o -iname '*MacFan.helper*')" ]]
done
ZIP="$WORK/feed/MacFan-Sparkle-Test-build3-arm64.zip"
ditto -c -k --sequesterRsrc --keepParent "$WORK/staging/MacFan-Sparkle-Test.app" "$ZIP"
SIG="$("$TOOLS/sign_update" --account "$ACCOUNT" -p "$ZIP")"
"$TOOLS/sign_update" --account "$ACCOUNT" --verify "$ZIP" "$SIG"
printf '%s\n' 'Local Sparkle test: original build 2 to test build 3 carrying Beta 3 Build 7 code. No public release.' > "${ZIP%.zip}.txt"
"$TOOLS/generate_appcast" --account "$ACCOUNT" --maximum-deltas 0 --channel beta --embed-release-notes --download-url-prefix 'http://localhost:8765/' "$WORK/feed"
FEED="$WORK/feed/appcast-arm64.xml"
"$TOOLS/sign_update" --account "$ACCOUNT" --verify "$FEED"
# Do not assume that a generator output has the intended URL and channel.
python3 - "$FEED" "$ZIP" "$SIG" <<'PY'
import sys, xml.etree.ElementTree as ET
from pathlib import Path
ns = {'s':'http://www.andymatuschak.org/xml-namespaces/sparkle'}
root = ET.parse(sys.argv[1]).getroot(); items = root.findall('./channel/item'); assert len(items) == 1
item = items[0]; zipfile = Path(sys.argv[2]); enc = item.find('enclosure')
assert item.findtext('s:version', namespaces=ns) == '3'
assert item.findtext('s:channel', namespaces=ns) == 'beta'
assert item.findtext('s:hardwareRequirements', namespaces=ns) == 'arm64'
assert enc is not None and enc.attrib['url'] == 'http://localhost:8765/' + zipfile.name
assert int(enc.attrib['length']) == zipfile.stat().st_size
assert enc.attrib['{' + ns['s'] + '}edSignature'] == sys.argv[3]
PY
# Negative controls: changing signed content must invalidate both signatures.
BADZIP="$WORK/staging/tampered.zip"
BADFEED="$WORK/staging/tampered.xml"
cp "$ZIP" "$BADZIP"
printf 'tampered' >> "$BADZIP"
if "$TOOLS/sign_update" --account "$ACCOUNT" --verify "$BADZIP" "$SIG" >/dev/null 2>&1; then
  echo 'ERROR: tampered ZIP passed verification' >&2; exit 1
fi
cp "$FEED" "$BADFEED"
python3 - "$BADFEED" <<'PYTEST'
from pathlib import Path
import sys
p = Path(sys.argv[1]); data = p.read_bytes(); old = b'<sparkle:version>3</sparkle:version>'
assert data.count(old) == 1
p.write_bytes(data.replace(old, b'<sparkle:version>4</sparkle:version>'))
PYTEST
if "$TOOLS/sign_update" --account "$ACCOUNT" --verify "$BADFEED" >/dev/null 2>&1; then
  echo 'ERROR: tampered appcast passed verification' >&2; exit 1
fi
echo 'PASS: tampered ZIP and appcast rejected by signature tool.'
# Remove the unpackaged staging app so Launch Services cannot choose it for relaunch.
rm -rf "$WORK/staging"
# Only store the test directory path for convenience; never store the private key.
printf '%s\n' "$WORK" > "$ROOT/releases/sparkle-local-test-path.txt"
echo "PASS: isolated original build 2 and signed test build 3 ready (Beta 3 Build 7 code). Production app unchanged."
printf '\nServer (leave running):\npython3 -m http.server 8765 --bind 127.0.0.1 --directory %q\n' "$WORK/feed"
printf '\nIn another Terminal window:\nopen -n %q\n' "$WORK/client/MacFan-Sparkle-Test.app"
