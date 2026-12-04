#!/bin/bash
# Stands in for every package manager, so tests never touch real packages.
# FAIL lists operations that should fail, for example "brew-upgrade pip-bar".
me=$(basename "$0")
echo "$me $*" >> "$HOME/calls.log"
fails() { [[ " $FAIL " == *" $1 "* ]]; }
done_file="$HOME/upgraded-$me"

# Version of an installed fake package: 2.0 once it has been upgraded
version() { grep -qx "$1" "$done_file" 2>/dev/null && echo 2.0 || echo 1.0; }

case "$me $*" in
    "brew outdated --cask --greedy-auto-updates --verbose")
        [ -n "$CASKS" ] && echo "selfapp (3.0) != 4.0"; exit 0 ;;
    "brew outdated --verbose")
        for p in alpha beta; do [ "$(version $p)" = 1.0 ] && echo "$p (1.0) < 2.0"; done; exit 0 ;;
    "brew list --versions") echo "alpha $(version alpha)"; echo "beta $(version beta)"; exit 0 ;;
    "pip3 show "*) echo "Version: 2.0"; exit 0 ;;
    "brew info --json=v2 "*)
        echo '{"formulae":[{"name":"alpha","desc":"A pretend package for testing","homepage":"https://example.com","license":"MIT","tap":"homebrew/core","versions":{"stable":"2.0"},"installed":[{"version":"1.0"}]}],"casks":[]}'
        exit 0 ;;
    "npm ls -g "*)
        for p in left right; do v=1; [ -f "$done_file" ] && v=2; echo "/lib/node_modules/$p:$p@$v"; done; exit 0 ;;
    "yarn global list --depth=0")
        [ -n "$GLOBALS" ] && echo "info \"@scope/yarnpkg@$(version y)\" has binaries:"; exit 0 ;;
    "yarn global upgrade") echo y > "$done_file"; exit 0 ;;
    "pnpm list -g --depth=0 --json")
        if [ -n "$GLOBALS" ]; then echo "[{\"dependencies\":{\"pnpmpkg\":{\"version\":\"$(version n)\"}}}]"
        else echo '[{"path":"/x"}]'; fi; exit 0 ;;
    "pnpm update -g") echo n > "$done_file"; exit 0 ;;
    "pipx list --short") [ -n "$GLOBALS" ] && echo "tool $(version t)"; exit 0 ;;
    "pipx upgrade-all"*)
        [[ "$*" == *--skip* ]] || echo t > "$done_file"; exit 0 ;;
    "softwareupdate -l")
        fails macos && { echo "Can't connect"; exit 1; }
        if [ -n "$MACOS" ]; then
            printf 'Software Update found:\n* Label: macOS X-1\n\tTitle: macOS X, Version: 27.4, Size: 1KiB,\n'
        else echo "No new software available."; fi; exit 0 ;;
esac

case "$me $1 $2" in
    "brew outdated "*)
        fails brew-check && { echo "offline" >&2; exit 1; }
        for p in alpha beta; do grep -qx "$p" "$done_file" 2>/dev/null || echo "$p"; done ;;
    "brew list --pinned") cat "$HOME/pinned" 2>/dev/null ;;
    "brew pin "*) echo "$2" >> "$HOME/pinned" ;;
    "brew unpin "*) sed -i '' "/^$2\$/d" "$HOME/pinned" ;;
    "brew upgrade "*)
        fails brew-upgrade && { echo "Error: beta failed to build"; echo alpha >> "$done_file"; exit 1; }
        shift
        names=${*:-alpha beta}
        for p in $names; do grep -qx "$p" "$HOME/pinned" 2>/dev/null || echo "$p" >> "$done_file"; done ;;
    "mas list "*)
        [ -n "$MAS_BLIND" ] && { echo "Warning: No installed apps found" >&2; exit 0; }
        echo "111 First App (1.0)" ;;
    "mas outdated "*)
        [ -n "$MAS_BLIND" ] && exit 0
        printf '111 First App (1.0 -> 2.0)\n222 Second App (1.0 -> 2.0)\n' ;;
    "pip3 list --outdated") printf 'Package Version Latest\n------- ------- ------\nfoo 1.0 2.0\nMy_Lib 1.5 2.0\n' ;;
    "pip3 install "*)
        for arg in "$@"; do
            [ "$prev" = "-c" ] && cp "$arg" "$HOME/constraints"
            prev=$arg
        done
        fails pip-managed && { echo "error: externally-managed-environment"; exit 1; }
        fails "pip-${!#}" && { echo "ERROR: no matching distribution"; exit 1; } ;;
    "gem outdated "*) echo "rdoc.rb:68: warning: already initialized constant" >&2
        printf 'rake (1.0 < 2.0)\nrack (1.0 < 2.0)\n' ;;
    "gem update "*)
        fails gem && { echo "ERROR: permission"; exit 1; }
        shift
        for p in ${*:-rake rack}; do echo "Successfully installed $p-2.0"; done ;;
    "npm outdated -g") [ -f "$done_file" ] || printf 'Package Current Wanted Latest\nleft 1 2 2\nright 1 2 2\n' ;;
    "npm update -g") touch "$done_file" ;;
    "gem "*|"pipx "*) [ -n "$SLOW" ] && sleep "$SLOW" ;;
esac
exit 0
