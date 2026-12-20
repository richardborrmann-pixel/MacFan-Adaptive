#!/bin/bash
# Run from the MacFan project root. Packages existing signed apps; no sudo.
set -euo pipefail
ROOT="$PWD"
[[ -f "$ROOT/scripts/verify-app-architecture.sh" && -f "$ROOT/LICENSE" && -f "$ROOT/Resources/MadidiProjectLogo.png" ]] || { echo 'Run from the MacFan project root.' >&2; exit 1; }
OUT="$ROOT/releases/dmg-beta3"
ARCHES=(arm64)
[[ "${MACFAN_PACKAGE_INTEL:-0}" != 1 ]] || { echo "Beta 3 public packaging is ARM64 only." >&2; exit 1; }
mkdir -p "$OUT"
for arch in "${ARCHES[@]}"; do
  bash scripts/verify-app-architecture.sh "releases/$arch/MacFan.app" "$arch"
  version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "releases/$arch/MacFan.app/Contents/Info.plist")
  [[ "$version" == 0.7.0 ]] || { echo "Unexpected version: $version" >&2; exit 1; }
  build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "releases/$arch/MacFan.app/Contents/Info.plist")
  [[ "$build" == 7 ]] || { echo "Unexpected build: $build; expected 7" >&2; exit 1; }
  tag=$(/usr/libexec/PlistBuddy -c 'Print :MacFanAdaptiveReleaseTag' "releases/$arch/MacFan.app/Contents/Info.plist")
  [[ "$tag" == v0.7.0-adaptive-beta.3 ]] || { echo "Unexpected release tag: $tag" >&2; exit 1; }
  [[ ! -e "$OUT/MacFan-Adaptive-0.7.0-beta.3-$arch.dmg" && ! -e "$OUT/MacFan-Adaptive-0.7.0-beta.3-$arch.dmg.sha256" ]] || { echo 'Output already exists; move previous DMG and checksum aside first.' >&2; exit 1; }
done
WORK=$(mktemp -d "${TMPDIR:-/tmp}/macfan-dmg.XXXXXX")
MOUNT="$WORK/mount"
mkdir "$MOUNT"
ATTACHED=0
cleanup() {
  if [[ "$ATTACHED" == 1 ]]; then
    if ! hdiutil detach "$MOUNT" >/dev/null; then
      echo "Could not detach $MOUNT; temporary files retained." >&2
      return
    fi
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
cat > "$WORK/design.swift" <<'SWIFT'
import AppKit
let args = CommandLine.arguments
let root = args[1], arch = args[2], logoPath = args[3]
let url = URL(fileURLWithPath: root)
let size = NSSize(width: 660, height: 440)
let image = NSImage(size: size, flipped: true) { _ in
    NSColor(srgbRed: 0.93, green: 0.95, blue: 0.96, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
    let ink = NSColor(srgbRed: 0.12, green: 0.18, blue: 0.23, alpha: 1)
    let muted = NSColor(srgbRed: 0.32, green: 0.39, blue: 0.43, alpha: 1)
    let green = NSColor(srgbRed: 0.20, green: 0.37, blue: 0.20, alpha: 1)
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ pt: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = ink, _ align: NSTextAlignment = .center) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        (s as NSString).draw(in: NSRect(x:x,y:y,width:w,height:pt*1.6), withAttributes: [.font:NSFont.systemFont(ofSize:pt,weight:weight), .foregroundColor:color,.paragraphStyle:p])
    }
    text("MacFan Adaptive", 0, 20, 660, 30, .semibold)
    text("Free & Open Source  ·  0.7.0 Beta 3  ·  " + (arch == "arm64" ? "Apple Silicon" : "Intel"), 0, 61, 660, 13, .medium, muted)
    text("Further development by Richard Borrmann",0,84,660,13,.regular,muted)
    muted.setStroke()
    let arrow = NSBezierPath(); arrow.lineWidth = 2.5
    arrow.move(to:NSPoint(x:340,y:181)); arrow.line(to:NSPoint(x:390,y:181))
    arrow.move(to:NSPoint(x:379,y:170)); arrow.line(to:NSPoint(x:390,y:181)); arrow.line(to:NSPoint(x:379,y:192)); arrow.stroke()
    text("Drag MacFan into Applications to install.",0,250,660,14,.medium,muted)
    NSColor(srgbRed:0.78,green:0.82,blue:0.83,alpha:1).setStroke()
    let line = NSBezierPath(); line.move(to:NSPoint(x:40,y:286)); line.line(to:NSPoint(x:620,y:286)); line.stroke()
    text("MADIDI KULLPANA ECOLODGE",145,306,380,14,.semibold,green,.left)
    text("Support our sustainable tourism project",145,330,380,12,.regular,muted,.left)
    text("in the Bolivian Amazon.",145,347,380,12,.regular,muted,.left)
    text("Double-click the logo to visit our website.",145,371,380,11,.regular,green,.left)
    text("Based on the original MacFan project by Alvin MR · MIT License",0,411,660,11,.regular,muted)
    return true
}
guard let data = image.tiffRepresentation, let rep = NSBitmapImageRep(data:data), let png = rep.representation(using:.png,properties:[:]) else { fatalError("Background rendering failed") }
try png.write(to:url.appendingPathComponent(".background/design.png"))
guard let logo = NSImage(contentsOfFile:logoPath), NSWorkspace.shared.setIcon(logo, forFile:url.appendingPathComponent("​.webloc").path, options:[]) else { fatalError("Custom Madidi icon failed") }
SWIFT
cat > "$WORK/layout.applescript" <<'APPLESCRIPT'
on run argv
    set folderAlias to (POSIX file (item 1 of argv)) as alias
    set bgAlias to (POSIX file ((item 1 of argv) & "/.background/design.png")) as alias
    tell application "Finder"
        open folderAlias
        set w to container window of folderAlias
        set current view of w to icon view
        set toolbar visible of w to false
        set statusbar visible of w to false
        set bounds of w to {150, 150, 810, 618}
        set opts to icon view options of w
        set arrangement of opts to not arranged
        set icon size of opts to 72
        set text size of opts to 12
        set background picture of opts to bgAlias
        set position of item "MacFan.app" of folderAlias to {190, 181}
        set position of item "Applications" of folderAlias to {470, 181}
        set position of item "​.webloc" of folderAlias to {45, 332}
        try
            set extension hidden of item "​.webloc" of folderAlias to true
        end try
        set position of item "LICENSE.txt" of folderAlias to {550, 332}
        try
            set extension hidden of item "LICENSE.txt" of folderAlias to true
        end try
        close w
        open folderAlias
        delay 2
        close container window of folderAlias
    end tell
end run
APPLESCRIPT
for arch in "${ARCHES[@]}"; do
  echo "=== Packaging $arch ==="
  APP="$ROOT/releases/$arch/MacFan.app"
  STAGE="$WORK/stage-$arch"
  mkdir -p "$STAGE/.background"
  ditto "$APP" "$STAGE/MacFan.app"
  ln -s /Applications "$STAGE/Applications"
  cp "$ROOT/LICENSE" "$STAGE/LICENSE.txt"
  python3 - "$STAGE/​.webloc" <<'PY'
import plistlib,sys
with open(sys.argv[1],'wb') as f: plistlib.dump({'URL':'https://madidi-kullpana-ecolodge.info/'},f)
PY
  cp "$ROOT/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"
  RW="$WORK/$arch-rw.dmg"
  STAGE_KB="$(du -sk "$STAGE" | awk '{print $1}')"
  SIZE_MB=$(( (STAGE_KB * 2 + 1023) / 1024 + 32 ))
  if (( SIZE_MB < 96 )); then SIZE_MB=96; fi
  echo "DMG staging capacity: ${SIZE_MB} MiB"
  hdiutil create -size "${SIZE_MB}m" -fs HFS+ -volname "MacFan Adaptive $arch" -srcfolder "$STAGE" -format UDRW "$RW" >/dev/null
  hdiutil attach "$RW" -nobrowse -mountpoint "$MOUNT" >/dev/null
  ATTACHED=1
  xcrun swift "$WORK/design.swift" "$MOUNT" "$arch" "$ROOT/Resources/MadidiProjectLogo.png"
  if command -v SetFile >/dev/null; then SetFile -a C "$MOUNT"; fi
  osascript "$WORK/layout.applescript" "$MOUNT"
  sync
  [[ -s "$MOUNT/.DS_Store" && -s "$MOUNT/.background/design.png" ]] || { echo 'Finder layout missing' >&2; exit 1; }
  hdiutil detach "$MOUNT" >/dev/null
  ATTACHED=0
  NAME="MacFan-Adaptive-0.7.0-beta.3-$arch.dmg"
  hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$WORK/$NAME" >/dev/null
  hdiutil verify "$WORK/$NAME" >/dev/null
  hdiutil attach "$WORK/$NAME" -readonly -nobrowse -mountpoint "$MOUNT" >/dev/null
  ATTACHED=1
  bash "$ROOT/scripts/verify-app-architecture.sh" "$MOUNT/MacFan.app" "$arch"
  cmp "$APP/Contents/Info.plist" "$MOUNT/MacFan.app/Contents/Info.plist"
  [[ "$(readlink "$MOUNT/Applications")" == /Applications && -s "$MOUNT/.DS_Store" && -s "$MOUNT/.background/design.png" ]]
  cmp "$ROOT/LICENSE" "$MOUNT/LICENSE.txt"
  hdiutil detach "$MOUNT" >/dev/null
  ATTACHED=0
  (cd "$WORK" && shasum -a 256 "$NAME" > "$NAME.sha256")
done
for arch in "${ARCHES[@]}"; do
  NAME="MacFan-Adaptive-0.7.0-beta.3-$arch.dmg"
  mv "$WORK/$NAME" "$WORK/$NAME.sha256" "$OUT/"
done
(cd "$OUT" && shasum -a 256 -c ./*.dmg.sha256)
ls -lh "$OUT"
echo "PASS: selected DMGs packaged and verified; not notarized."
