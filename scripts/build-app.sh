#!/bin/bash
# Builds "build/Package Updater.app", signed for local use.
set -euo pipefail
cd "$(dirname "$0")/.."
# UNIVERSAL=1 builds for both Apple silicon and Intel Macs
flags=(-c release)
[ -z "${UNIVERSAL:-}" ] || flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/PackageUpdater"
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
