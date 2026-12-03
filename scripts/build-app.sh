#!/bin/bash
# Builds "build/Package Updater.app" for this Mac's processor, signed for local use.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
binary="$(swift build -c release --show-bin-path)/PackageUpdater"
app="${APP:-build/Package Updater.app}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
# BUNDLE_ID builds a copy that keeps its own settings, for trying things out
[ -z "${BUNDLE_ID:-}" ] || plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
install -m 755 Engine/update-all-packages.sh "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
