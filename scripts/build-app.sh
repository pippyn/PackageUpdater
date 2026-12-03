#!/bin/bash
# Builds "build/Package Updater.app" for this Mac's processor, signed for local use.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
binary="$(swift build -c release --show-bin-path)/PackageUpdater"
app="build/Package Updater.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
install -m 755 Engine/update-all-packages.sh "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
