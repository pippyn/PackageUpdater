#!/bin/bash
# Makes the disk image to give to others: dist/PackageUpdater-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
UNIVERSAL=1 APP="$stage/Package Updater.app" scripts/build-app.sh
ln -s /Applications "$stage/Applications"
cp Resources/How-to-install.txt "$stage/How to install.txt"
mkdir -p dist
image="dist/PackageUpdater-$version.dmg"
hdiutil create -quiet -ov -format UDZO -volname "Package Updater" -srcfolder "$stage" "$image"
echo "Made $image"
