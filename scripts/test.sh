#!/bin/bash
# Runs the app's tests and the engine's tests. Nothing real is upgraded.
cd "$(dirname "$0")/.." || exit 1
macros="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
flags=()
[ -d "$macros" ] && flags=(-Xswiftc -plugin-path -Xswiftc "$macros")
swift test "${flags[@]}" || exit 1
cd Engine/tests || exit 1
PYTHONDONTWRITEBYTECODE=1 exec python3 -m unittest test_updater
