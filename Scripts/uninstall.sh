#!/bin/bash
# Removes everything FocusFlow leaves outside the app bundle (use it if the app was simply dragged to the Trash).
set -u
BID=com.focusflow.app
pkill -x FocusFlow 2>/dev/null; sleep 0.5
defaults delete $BID 2>/dev/null
for p in "$HOME/Library/Application Support/FocusFlow" "$HOME/Library/Preferences/$BID.plist" "$HOME/Library/Caches/$BID" \
         "$HOME/Library/Caches/FocusFlow" "$HOME/Library/Saved Application State/$BID.savedState" \
         "$HOME/Library/HTTPStorages/$BID" "$HOME/Library/WebKit/$BID" "$HOME/Library/Logs/FocusFlow"; do
  [ -e "$p" ] && rm -rf "$p" && echo "removed: $p"
done
killall cfprefsd 2>/dev/null
for a in /Applications/FocusFlow.app "$HOME/Applications/FocusFlow.app"; do
  [ -e "$a" ] && osascript -e "tell application \"Finder\" to delete POSIX file \"$a\"" >/dev/null && echo "moved to Trash: $a"
done
echo "FocusFlow removed."
