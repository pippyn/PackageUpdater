# Package Updater

A Mac app that updates Homebrew, App Store, pip, RubyGems, npm, yarn, pnpm,
pipx and macOS from one window and a menu bar icon. It runs the shell script in
`Engine/`, which is bundled inside the app.

## Features

- Menu bar icon, Run, Check, Stop, live output and waiting updates
- History and statistics
- Held packages, a schedule and notifications
- An info button beside package names, showing the description, versions and links
- Warnings for repeated failures and missed runs
- A button that opens the App Store for waiting app updates
- The app installs its own new versions
- The menu bar icon or the Dock icon can be hidden

## Build

Needs the Swift toolchain (Xcode or its Command Line Tools) and macOS 14 or later.

    scripts/build-app.sh
    open "build/Package Updater.app"

## Share

    scripts/package.sh

This makes `dist/PackageUpdater-<version>.dmg` for Apple silicon and Intel Macs,
with install notes inside. The app is signed for local use only, so macOS asks
each person to allow it the first time.

## Release

Raise the version in `Resources/Info.plist`, commit and push, then:

    scripts/release.sh "What is new"

This publishes the disk image and its signature as a GitHub release. Installed
copies look there once a day and can install it themselves.

Releases are signed with the key in `~/.config/package-updater/signing.key`.
Keep a backup of it: without it, installed copies cannot be updated from the
app any more. Never commit or share it.

## Test

    scripts/test.sh

Tests use fake package managers in a temporary folder; nothing real is upgraded.
To try the app against a test setup, set `PU_HOME` and `PU_ENGINE`.

## License

MIT, see [LICENSE](LICENSE).
