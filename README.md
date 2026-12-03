# Package Updater

A Mac app that updates Homebrew, App Store, pip, RubyGems, npm, yarn, pnpm,
pipx and macOS from one window and a menu bar icon. It runs the shell script in
`Engine/`, which it carries inside the app.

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

## Progress

- [x] Menu bar icon, Run, Check, Stop, live output, waiting updates
- [x] History and statistics
- [x] Held packages, schedule, notifications
- [x] Packaging for other Macs
- [x] Check for a new version of the app
- [x] Warnings for repeated failures and missed runs, App Store shortcut
- [x] The app installs its own updates
- [x] Menu bar and Dock icons can be hidden

## License

MIT, see [LICENSE](LICENSE).
