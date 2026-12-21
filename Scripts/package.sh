#!/bin/bash
# Builds the app (unless --no-build) and creates dist/FocusFlow.dmg with a drag-to-Applications layout.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${1:-}" = "--no-build" ] || ./Scripts/build.sh

APP="dist/FocusFlow.app"
DMG="dist/FocusFlow.dmg"
STAGE="$(mktemp -d)/FocusFlow"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Прочети ме.txt" <<'T'
Инсталиране: плъзни FocusFlow върху папката Applications.
Деинсталиране: Настройки → За приложението → Деинсталирай (премахва всичко).
Първо стартиране: щракни с десен бутон върху FocusFlow → Отвори → Отвори
(приложението е подписано локално, без Apple Developer сертификат).
T
rm -f "$DMG"
hdiutil create -volname "FocusFlow" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "✔ $DMG ($(du -h "$DMG" | cut -f1))"
