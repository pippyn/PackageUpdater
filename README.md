# Package Updater

A Mac app that updates Homebrew, App Store, pip, RubyGems, npm, yarn, pnpm,
pipx and macOS from one window and a menu bar icon. It runs the shell script in
`Engine/`, which it carries inside the app.

## Build

Needs the Swift toolchain (Xcode or its Command Line Tools) and macOS 14 or later.

    scripts/build-app.sh
    open "build/Package Updater.app"

## Test

    scripts/test.sh

Tests use fake package managers in a temporary folder; nothing real is upgraded.
To try the app against a test setup, set `PU_HOME` and `PU_ENGINE`.

## Progress

- [x] Menu bar icon, Run, Check, Stop, live output, waiting updates
- [x] History and statistics
- [ ] Held packages, schedule, notifications
- [ ] Packaging for other Macs
