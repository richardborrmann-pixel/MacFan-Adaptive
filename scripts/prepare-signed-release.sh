#!/usr/bin/env bash
# Prepare a local, signed ARM64 Beta 3 release. No upload, no key export.
set -euo pipefail
ROOT="$PWD"
[[ "$(uname -m)" == arm64 && "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" != 1 ]]
[[ -f Package.swift && -f scripts/build-app.sh && -f scripts/build-release-dmgs.sh ]]
[[ "$(git branch --show-current)" == development-beta3-menubar ]] || { echo 'Wrong branch.' >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo 'Commit reviewed changes first; working tree must be clean.' >&2; exit 1; }
COMMIT="$(git rev-parse HEAD)"
TAG=v0.7.0-adaptive-beta.3
VERSION=0.7.0
BUILD=7
STEM=MacFan-Adaptive-0.7.0-beta.3-arm64
ACCOUNT=MacFan-Adaptive
PUB='Qq4uM66qUSNPcNZP0pSENZM2MDF9bnqDyz4eqLovcNs='
PREFIX="https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases/download/$TAG/"
TOOLS="$ROOT/.build/artifacts/sparkle/Sparkle/bin"
# Do not silently change a published build. Require the exact reviewed dependency.
python3 - <<'PY'
import json, plistlib
p=next(x for x in json.load(open('Package.resolved'))['pins'] if x['identity']=='sparkle')
assert p['state']['version']=='2.11.0' and p['state']['revision']=='bef2743ccad93e1c04e70c44cd80252d90d2637f'
d=plistlib.load(open('Resources/Info.plist','rb'))
assert d['MacFanAdaptiveReleaseTag']=='v0.7.0-adaptive-beta.3'
assert d['SURequireFeedBundleIdentifier'] is True and d['SURequireSignedFeed'] is True
assert d['SUVerifyUpdateBeforeExtraction'] is True and d['SUAllowsPackageUpdates'] is False
PY
[[ -s "$HOME/MacFan-Private-Backup/MacFan-Signing-Backup.dmg" ]] || { echo 'Encrypted offline key backup not found at expected path.' >&2; exit 1; }
[[ "$("$TOOLS/generate_keys" --account "$ACCOUNT" -p)" == "$PUB" ]] || { echo 'Wrong production signing key.' >&2; exit 1; }
# Release directory is unique, never overwrite a release package.
mkdir -p releases
OUT="$(mktemp -d "$ROOT/releases/beta3-signed-XXXXXX")"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/macfan-release.XXXXXX")"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT
mkdir "$OUT/feed" "$OUT/downloads"
printf '%s\n' "$COMMIT" > "$OUT/source-commit.txt"
echo "=== VERIFIED RELEASE CANDIDATE ==="
APP="$ROOT/build/MacFan.app"
INFO="$APP/Contents/Info.plist"

[[ -f "$ROOT/build/release-candidate-commit.txt" ]]
[[ -f "$ROOT/build/release-candidate-cdhash.txt" ]]

[[ "$(cat "$ROOT/build/release-candidate-commit.txt")" == "$COMMIT" ]] || {
    echo 'Release candidate source commit mismatch.' >&2
    exit 1
}

bash scripts/verify-app-architecture.sh "$APP" arm64

APP_HASH="$(codesign -dv --verbose=4 "$APP" 2>&1 | sed -n 's/^CDHash=//p')"

[[ -n "$APP_HASH" && "$APP_HASH" == "$(cat "$ROOT/build/release-candidate-cdhash.txt")" ]] || {
    echo 'Release candidate CDHash mismatch.' >&2
    exit 1
}

printf '%s\n' "$APP_HASH" > "$OUT/app-cdhash.txt"

echo "PASS: Exact recorded release candidate selected."
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO")" == "$BUILD" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO")" == "$VERSION" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :MacFanAdaptiveReleaseTag' "$INFO")" == "$TAG" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/Info.plist")" == 2.11.0 ]]
for f in MacFan-LICENSE.txt NOTICE.txt Sparkle-LICENSE.txt; do cmp "$ROOT/Resources/Licenses/$f" "$APP/Contents/Resources/Licenses/$f"; done
swift run -c release macfan-safetycheck | tee "$OUT/safetycheck.log"
[[ "$(git rev-parse HEAD)" == "$COMMIT" && -z "$(git status --porcelain)" ]] || { echo 'Tracked source changed during build.' >&2; exit 1; }
echo '=== ZIP ==='
ZIP="$OUT/feed/$STEM.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
mkdir "$STAGE/unzip"
ditto -x -k "$ZIP" "$STAGE/unzip"
bash scripts/verify-app-architecture.sh "$STAGE/unzip/MacFan.app" arm64
cmp "$INFO" "$STAGE/unzip/MacFan.app/Contents/Info.plist"
rm -rf "$STAGE/unzip"
# Use the known DMG builder inside an isolated tree, so old releases stay untouched.
echo '=== DMG ==='
DMGROOT="$STAGE/dmg-builder"
mkdir -p "$DMGROOT/scripts" "$DMGROOT/Resources" "$DMGROOT/releases/arm64"
cp scripts/build-release-dmgs.sh scripts/verify-app-architecture.sh "$DMGROOT/scripts/"
cp LICENSE "$DMGROOT/"
cp Resources/MadidiProjectLogo.png Resources/AppIcon.icns "$DMGROOT/Resources/"
ditto "$APP" "$DMGROOT/releases/arm64/MacFan.app"
(cd "$DMGROOT" && MACFAN_PACKAGE_INTEL=0 bash scripts/build-release-dmgs.sh)
cp "$DMGROOT/releases/dmg-beta3/$STEM.dmg" "$OUT/downloads/"
hdiutil verify "$OUT/downloads/$STEM.dmg"
rm -rf "$DMGROOT"
# Sign only the already verified ZIP and the appcast in this fresh directory.
echo '=== SIGNED FEED ==='
cat > "$OUT/feed/$STEM.txt" <<'NOTES'
MacFan Adaptive 0.7.0 Beta 3 - Apple Silicon

- Selva Learning: measurement-based cooling and battery reference learning.
- Interactive rainforest landscapes with progressive milestones.
- Passive fan operating profiles and speed stability diagnostics.
- Battery capacity reference measurements and local comparisons.
- Improved window management and responsive fan cards.
- Reduced display resource consumption and adaptive monitoring.
- Seven interface languages: English, German, Spanish, French,
  Italian, Polish and Brazilian Portuguese.
- Local measurement history and signed Sparkle updates.

Learning progress is not a measurement of component wear,
dust accumulation or remaining lifetime.

macOS 14 or later; Apple Silicon only.
Monitoring only: fan control remains with macOS.
Ad-hoc signed, not notarized. Beta software.
NOTES
SIG="$("$TOOLS/sign_update" --account "$ACCOUNT" -p "$ZIP")"
"$TOOLS/sign_update" --account "$ACCOUNT" --verify "$ZIP" "$SIG"
"$TOOLS/generate_appcast" --account "$ACCOUNT" --maximum-deltas 0 --channel beta --embed-release-notes --download-url-prefix "$PREFIX" "$OUT/feed"
FEED="$OUT/feed/appcast-arm64.xml"
"$TOOLS/sign_update" --account "$ACCOUNT" --verify "$FEED"
python3 - "$FEED" "$ZIP" "$SIG" "$PREFIX" <<'PY'
import sys, xml.etree.ElementTree as ET
from pathlib import Path
ns={'s':'http://www.andymatuschak.org/xml-namespaces/sparkle'}
root=ET.parse(sys.argv[1]).getroot(); channel=root.find('channel'); assert channel is not None
assert channel.findtext('s:bundleIdentifier',namespaces=ns)=='io.github.richardborrmann-pixel.MacFanAdaptive'
items=channel.findall('item'); assert len(items)==1
item=items[0]; enc=item.find('enclosure'); zipfile=Path(sys.argv[2]); assert enc is not None
for key,value in {'version':'7','shortVersionString':'0.7.0','channel':'beta','hardwareRequirements':'arm64','minimumSystemVersion':'14.0'}.items():
    assert item.findtext('s:'+key,namespaces=ns)==value, key
assert item.find('s:deltas',ns) is None
assert enc.attrib['url']==sys.argv[4]+zipfile.name
assert int(enc.attrib['length'])==zipfile.stat().st_size
assert enc.attrib['{'+ns['s']+'}edSignature']==sys.argv[3]
assert enc.attrib.get('{'+ns['s']+'}installationType','application')=='application'
print('PASS: signed production appcast identity, architecture, build and URL.')
PY
cp "$ZIP" "$OUT/downloads/"
(cd "$OUT/downloads" && shasum -a 256 "$STEM.zip" > "$STEM.zip.sha256" && shasum -a 256 "$STEM.dmg" > "$STEM.dmg.sha256" && shasum -a 256 -c "$STEM.zip.sha256" && shasum -a 256 -c "$STEM.dmg.sha256")
"$TOOLS/sign_update" --account "$ACCOUNT" --verify "$OUT/downloads/$STEM.zip" "$SIG"
[[ "$(git rev-parse HEAD)" == "$COMMIT" && -z "$(git status --porcelain)" ]]
printf 'PASS: Local beta 3 release prepared, not published.\nOutput: %s\n' "$OUT"
ls -lh "$OUT/downloads" "$FEED"
