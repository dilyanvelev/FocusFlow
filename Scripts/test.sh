#!/bin/bash
# Runs the unit tests. XCTest is not available with Command Line Tools only, so Swift Testing is used;
# the extra flags point the compiler at the Testing framework shipped with the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
CLT=/Library/Developer/CommandLineTools
F="$CLT/Library/Developer/Frameworks"
if [ -d "$F/Testing.framework" ]; then
  swift test -Xswiftc -F"$F" -Xlinker -F"$F" -Xlinker -rpath -Xlinker "$F" \
    -Xswiftc -plugin-path -Xswiftc "$CLT/usr/lib/swift/host/plugins/testing" \
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays "$@"
else
  swift test "$@"   # full Xcode installed
fi
