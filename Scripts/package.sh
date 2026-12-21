#!/bin/bash
# Builds the app (unless --no-build) and creates dist/FocusFlow.dmg: a styled installer window with the app and
# an Applications shortcut (background, icon positions). Styling uses Finder through AppleScript;
# if macOS does not allow that (Automation permission), the DMG is still created, just with a plain layout.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${1:-}" = "--no-build" ] || ./Scripts/build.sh

APP="dist/FocusFlow.app"
DMG="dist/FocusFlow.dmg"
VOL="FocusFlow"
WORK="$(mktemp -d)"
STAGE="$WORK/stage"
RW="$WORK/rw.dmg"
trap 'hdiutil detach "/Volumes/$VOL" -force >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp Resources/dmg-background.tiff "$STAGE/.background/background.tiff"

hdiutil detach "/Volumes/$VOL" -force >/dev/null 2>&1 || true
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 24m "$RW" >/dev/null
hdiutil attach "$RW" -noverify -noautoopen -mountpoint "/Volumes/$VOL" >/dev/null
SetFile -a V "/Volumes/$VOL/.background" 2>/dev/null || true

STYLED=yes
osascript >/dev/null 2>&1 <<APPLESCRIPT || STYLED=no
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "FocusFlow.app" of container window to {165, 185}
    set position of item "Applications" of container window to {495, 185}
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
[ "$STYLED" = yes ] || echo "! Finder styling was not applied (allow Automation for this terminal/app and run again for the styled window)"

sync; sleep 1
for i in 1 2 3 4 5; do hdiutil detach "/Volumes/$VOL" >/dev/null 2>&1 && break || sleep 2; done
rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "✔ $DMG ($(du -h "$DMG" | cut -f1)), styled: $STYLED"
