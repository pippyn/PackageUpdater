#!/bin/bash
# Publishes the version in Resources/Info.plist as a GitHub release, which is
# what the app's own update check looks at.
#
#   scripts/release.sh "What is new in this version"
set -euo pipefail
cd "$(dirname "$0")/.."
notes=${1:?Give a short description of what is new}
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
git fetch -q origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "Push main first." >&2; exit 1; }
if gh release view "v$version" >/dev/null 2>&1; then
    echo "v$version is already released. Raise the version in Resources/Info.plist." >&2
    exit 1
fi
# Installed copies only accept a signature from the key they were built with
expected=$(sed -nE 's/.*static let publicKey = "([^"]+)".*/\1/p' Sources/UpdaterCore/Installer.swift)
[ "$(swift scripts/signing.swift public)" = "$expected" ] ||
    { echo "The signing key does not match the one in the app." >&2; exit 1; }
scripts/test.sh
scripts/package.sh
image="dist/PackageUpdater-$version.dmg"
swift scripts/signing.swift sign "$image"
gh release create "v$version" "$image" "$image.sig" \
    --target "$(git rev-parse HEAD)" --title "Package Updater $version" --notes "$notes"
