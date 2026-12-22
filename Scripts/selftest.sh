#!/bin/bash
# End-to-end self-test of the built app (real window, real clock, real audio engine).
# Usage: Scripts/selftest.sh   (needs dist/FocusFlow.app; uses ffmpeg/lame/afconvert only to make audio fixtures)
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${APP:-dist/FocusFlow.app}"
WORK="${TMPDIR:-/tmp}/focusflow-selftest"
rm -rf "$WORK"; mkdir -p "$WORK/fixtures"
F="$WORK/fixtures"
# 2 s test tones in the three supported formats, a corrupt mp3 and an unsupported file.
python3 - "$F/test.wav" <<'P'
import struct, math, sys, wave
w=wave.open(sys.argv[1],"wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100)
w.writeframes(b"".join(struct.pack("<h", int(8000*math.sin(2*math.pi*440*i/44100))) for i in range(88200))); w.close()
P
afconvert -f m4af -d aac "$F/test.wav" "$F/test.m4a"
ffmpeg -loglevel error -y -i "$F/test.wav" -codec:a libmp3lame "$F/test.mp3"
python3 -c "print(\"this is not audio \" * 400)" > "$F/bad.mp3"
echo "not audio" > "$F/test.txt"
# Quit a running FocusFlow normally: a kill would lose the time of the session in progress.
if pgrep -x FocusFlow >/dev/null; then
  osascript -e 'quit app id "com.focusflow.app"' >/dev/null 2>&1 || true
  for _ in $(seq 50); do pgrep -x FocusFlow >/dev/null || break; sleep 0.2; done
  if pgrep -x FocusFlow >/dev/null; then echo "FocusFlow is still running; quit it and run again."; exit 1; fi
fi
defaults delete FocusFlowSelfTest 2>/dev/null || true; rm -f "$HOME/Library/Preferences/FocusFlowSelfTest.plist"
set +o pipefail
"$APP/Contents/MacOS/FocusFlow" --selftest "$WORK" | tee "$WORK/stdout.txt"
echo
echo "=== relaunch: do the settings, position and statistics survive a restart? ==="
sleep 1
"$APP/Contents/MacOS/FocusFlow" --selftest-verify "$WORK" | tee -a "$WORK/stdout.txt"
defaults delete FocusFlowSelfTest 2>/dev/null || true; rm -f "$HOME/Library/Preferences/FocusFlowSelfTest.plist"
FAILS=$(grep -c "^FAIL" "$WORK/stdout.txt" || true)
echo "total FAIL lines: $FAILS"
echo "report: $WORK/selftest-report.txt, screenshots: $WORK/shots"

[ "$FAILS" = "0" ]
