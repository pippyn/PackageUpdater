#!/bin/bash
# Update all package managers and packages
# - Manual run: outputs to terminal + popup at end
# - Scheduled run: logs to file + popup at end

# >>> PATH
# Use the same tools from Terminal, the schedule and the dashboard.
# The last directory listed here ends up first in PATH.
for dir in \
    "$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)" \
    "$(ls -d /usr/local/lib/ruby/gems/*/bin 2>/dev/null | sort -V | tail -1)" \
    /usr/local/opt/ruby/bin \
    /opt/homebrew/sbin \
    /opt/homebrew/bin \
    "$(ls -d /opt/homebrew/lib/ruby/gems/*/bin 2>/dev/null | sort -V | tail -1)" \
    /opt/homebrew/opt/ruby/bin; do
    [ -d "$dir" ] && PATH="$dir:$PATH"
done
export PATH
# <<< PATH

# >>> TIMEOUT
# Not every macOS version has a "timeout" command; Perl can do the same
if ! command -v timeout >/dev/null 2>&1; then
    timeout() { /usr/bin/perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
fi
# <<< TIMEOUT

# True when a command can be used. macOS's own pip3 and gem cannot: on a Mac
# without developer tools pip3 only asks to install them, and updating the
# system's gems needs an administrator.
usable() {
    local path
    path=$(command -v "$1") || return 1
    case $path in
        /usr/bin/pip3|/usr/bin/gem) return 1 ;;
    esac
}

# Sets ALL_MANAGERS to the package managers this Mac has
declare -a ALL_MANAGERS=()
detect_managers() {
    ALL_MANAGERS=()
    command -v brew &>/dev/null && ALL_MANAGERS+=("brew")
    command -v mas &>/dev/null && ALL_MANAGERS+=("mas")
    usable pip3 && ALL_MANAGERS+=("pip")
    usable gem && ALL_MANAGERS+=("gem")
    command -v npm &>/dev/null && ALL_MANAGERS+=("npm")
    command -v yarn &>/dev/null && ALL_MANAGERS+=("yarn")
    command -v pnpm &>/dev/null && ALL_MANAGERS+=("pnpm")
    command -v pipx &>/dev/null && ALL_MANAGERS+=("pipx")
    command -v softwareupdate &>/dev/null && ALL_MANAGERS+=("macos")
}

# The app asks which managers there are, so both look in the same places
if [ "$1" = "--list-managers" ]; then
    detect_managers
    printf '%s\n' "${ALL_MANAGERS[@]}"
    exit 0
fi

# Prints what a package manager knows about one package, for the app to show
package_info() {
    local manager=$1 name=$2 id
    # A leading dash could be mistaken for a command option
    case $name in ""|-*) return 1 ;; esac
    case $manager in
        brew) HOMEBREW_NO_AUTO_UPDATE=1 timeout 60 brew info --json=v2 "$name" ;;
        brew-apps) HOMEBREW_NO_AUTO_UPDATE=1 timeout 60 brew info --json=v2 --cask "$name" ;;
        mas)
            # The App Store is asked by number, the app only knows the name
            id=$(timeout 60 mas list 2>/dev/null |
                sed -nE 's/^ *([0-9]+) +(.*[^ ]) +\([^()]*\) *$/\1	\2/p' |
                WANTED="$name" awk -F'\t' '$2 == ENVIRON["WANTED"] { print $1; exit }')
            [ -n "$id" ] && timeout 60 mas lookup --json "$id" ;;
        pip) timeout 60 pip3 show "$name" ;;
        gem) timeout 60 gem info -e "$name" ;;
        npm|yarn|pnpm) timeout 60 npm view "$name" description homepage version license --json ;;
        pipx) timeout 60 pipx runpip "$name" show "$name" ;;
        *) return 1 ;;
    esac
}
if [ "$1" = "--info" ]; then
    package_info "$2" "$3"
    exit $?
fi

# Without a UTF-8 locale (schedule, dashboard) the spinner prints broken characters
export LANG="${LANG:-en_US.UTF-8}"

LOG_FILE="$HOME/.local/logs/package-updates.log"
SUMMARY_FILE="$HOME/.local/logs/package-updates-summary.txt"
HISTORY_FILE="$HOME/.local/logs/package-updates-history.json"
TEMP_DIR="$HOME/.local/logs/update-temp"
LOCK_FILE="$HOME/.local/logs/update.lock"
RUN_LOG_DIR="$HOME/.local/logs/update-runs"
RUN_LOG=/dev/null  # set once a real run starts
PENDING_DIR="$HOME/.local/logs/pending"  # updates still waiting, one file per manager
HOLD_FILE="$HOME/.config/update-packages/held.txt"  # one "manager:package" per line
MAX_HISTORY=100000  # runs (and their logs) to keep
mkdir -p "$(dirname "$LOG_FILE")" "$TEMP_DIR"

# Show history function
show_history() {
    local count="${1:-10}"

    if [ ! -f "$HISTORY_FILE" ]; then
        echo "No update history found."
        exit 0
    fi

    echo -e "\033[1m╭─────────────────────────────────────╮\033[0m"
    echo -e "\033[1m│\033[0m       \033[0;36m📋 Update History\033[0m             \033[1m│\033[0m"
    echo -e "\033[1m╰─────────────────────────────────────╯\033[0m"
    echo ""

    # Read and display last N entries
    tail -n "$count" "$HISTORY_FILE" | while read -r line; do
        date=$(echo "$line" | sed -n 's/.*"date":"\([^"]*\)".*/\1/p')
        duration=$(echo "$line" | sed -n 's/.*"duration":"\([^"]*\)".*/\1/p')
        total=$(echo "$line" | sed -n 's/.*"total_updated":\([0-9]*\).*/\1/p')
        packages=$(echo "$line" | sed -n 's/.*"packages":\[\([^]]*\)\].*/\1/p' | tr -d '"' | tr ',' '\n')

        if [ "$total" -gt 0 ] 2>/dev/null; then
            echo -e "\033[1;33m● $date\033[0m  \033[2m($duration)\033[0m"
            echo -e "  \033[0;32m$total packages updated:\033[0m"
            echo "$packages" | while read -r pkg; do
                [ -n "$pkg" ] && echo -e "    \033[2m$pkg\033[0m"
            done
        else
            echo -e "\033[2m○ $date  ($duration) - No updates\033[0m"
        fi
        echo ""
    done

    exit 0
}

# Show statistics function
show_stats() {
    if [ ! -f "$HISTORY_FILE" ]; then
        echo "No update history found."
        exit 0
    fi

    echo -e "\033[1m╭─────────────────────────────────────╮\033[0m"
    echo -e "\033[1m│\033[0m       \033[0;36m📊 Update Statistics\033[0m          \033[1m│\033[0m"
    echo -e "\033[1m╰─────────────────────────────────────╯\033[0m"
    echo ""

    # Total runs
    total_runs=$(wc -l < "$HISTORY_FILE" | tr -d ' ')
    runs_with_updates=$(grep -c '"total_updated":[1-9]' "$HISTORY_FILE" 2>/dev/null || echo "0")

    # Extract all packages
    all_packages=$(grep -o '"packages":\[[^]]*\]' "$HISTORY_FILE" | sed 's/"packages":\[//;s/\]//;s/"//g' | tr ',' '\n' | grep -v '^$')

    if [ -n "$all_packages" ]; then
        total_packages=$(echo "$all_packages" | wc -l | tr -d ' ')
    else
        total_packages=0
    fi

    # Count by manager (default to 0 if empty)
    count_manager() {
        local pattern="$1"
        local result
        if [ -n "$all_packages" ]; then
            result=$(echo "$all_packages" | grep -c "$pattern" 2>/dev/null) || result=0
        else
            result=0
        fi
        echo "${result:-0}"
    }

    brew_count=$(count_manager "^brew:")
    pip_count=$(count_manager "^pip:")
    npm_count=$(count_manager "^npm:")
    gem_count=$(count_manager "^gem:")
    pipx_count=$(count_manager "^pipx:")
    mas_count=$(count_manager "^mas:")

    # Most frequently updated packages
    if [ -n "$all_packages" ]; then
        frequent=$(echo "$all_packages" | sort | uniq -c | sort -rn | head -10)
    else
        frequent=""
    fi

    # First and last update dates
    first_date=$(head -1 "$HISTORY_FILE" | sed -n 's/.*"date":"\([^"]*\)".*/\1/p')
    last_date=$(tail -1 "$HISTORY_FILE" | sed -n 's/.*"date":"\([^"]*\)".*/\1/p')

    echo -e "\033[1mOverview\033[0m"
    echo -e "  Total runs:          \033[0;36m$total_runs\033[0m"
    echo -e "  Runs with updates:   \033[0;36m$runs_with_updates\033[0m"
    echo -e "  Total packages:      \033[0;36m$total_packages\033[0m"
    echo -e "  Period:              \033[2m$first_date → $last_date\033[0m"
    echo ""

    echo -e "\033[1mUpdates by Manager\033[0m"
    [ "$brew_count" -gt 0 ] 2>/dev/null && echo -e "  Homebrew:    \033[0;33m$brew_count\033[0m"
    [ "$pip_count" -gt 0 ] 2>/dev/null && echo -e "  pip:         \033[0;33m$pip_count\033[0m"
    [ "$npm_count" -gt 0 ] 2>/dev/null && echo -e "  npm:         \033[0;33m$npm_count\033[0m"
    [ "$gem_count" -gt 0 ] 2>/dev/null && echo -e "  RubyGems:    \033[0;33m$gem_count\033[0m"
    [ "$pipx_count" -gt 0 ] 2>/dev/null && echo -e "  pipx:        \033[0;33m$pipx_count\033[0m"
    [ "$mas_count" -gt 0 ] 2>/dev/null && echo -e "  App Store:   \033[0;33m$mas_count\033[0m"
    if [ "$total_packages" -eq 0 ] 2>/dev/null; then
        echo -e "  \033[2mNo updates recorded yet\033[0m"
    fi
    echo ""

    echo -e "\033[1mMost Frequently Updated\033[0m"
    if [ -n "$frequent" ]; then
        echo "$frequent" | while read -r count pkg; do
            [ -n "$pkg" ] && echo -e "  \033[0;32m$count×\033[0m  \033[2m$pkg\033[0m"
        done
    else
        echo -e "  \033[2mNo updates recorded yet\033[0m"
    fi
    echo ""

    exit 0
}

# Parse arguments
VERBOSE=false
DRY_RUN=false
CHECK_ONLY=false
ONLY_MANAGERS=""
while [[ $# -gt 0 ]]; do
    case $1 in
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -c|--check)
            CHECK_ONLY=true
            shift
            ;;
        -o|--only)
            if [ -n "$2" ] && [[ ! "$2" =~ ^- ]]; then
                ONLY_MANAGERS="$2"
                shift 2
            else
                echo "Error: --only requires a comma-separated list of managers"
                echo "Available: brew, mas, pip, gem, npm, yarn, pnpm, pipx, macos"
                exit 1
            fi
            ;;
        -l|--history)
            if [[ "$2" =~ ^[0-9]+$ ]]; then
                show_history "$2"
            else
                show_history 10
            fi
            ;;
        -s|--stats)
            show_stats
            ;;
        -h|--help)
            echo "Usage: $(basename "$0") [options]"
            echo ""
            echo "Options:"
            echo "  -v, --verbose       Show all command output"
            echo "  -c, --check         Check for updates without installing"
            echo "  -n, --dry-run       Show what would be updated (alias for --check)"
            echo "  -o, --only LIST     Update only specified managers (comma-separated)"
            echo "                      Available: brew, mas, pip, gem, npm, yarn, pnpm, pipx, macos"
            echo "  -l, --history [N]   Show last N updates (default: 10)"
            echo "  -s, --stats         Show update statistics"
            echo "  -h, --help          Show this help message"
            echo ""
            echo "Examples:"
            echo "  $(basename "$0")                  # Update all managers"
            echo "  $(basename "$0") --check         # Check without updating"
            echo "  $(basename "$0") --only brew,pip # Update only Homebrew and pip"
            echo "  $(basename "$0") --stats         # Show statistics"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# --check is an alias for --dry-run
if $CHECK_ONLY; then
    DRY_RUN=true
fi

# Detect if running interactively
if [ -t 1 ]; then
    INTERACTIVE=true
else
    INTERACTIVE=false
    exec >> "$LOG_FILE" 2>&1
fi

# Only one run at a time: runs share the temp and summary files.
take_lock() {
    (set -C; echo $$ > "$LOCK_FILE") 2>/dev/null
}
if ! take_lock; then
    OTHER_PID=$(cat "$LOCK_FILE" 2>/dev/null)
    # A lock left behind by a run that no longer exists is removed
    if [ -n "$OTHER_PID" ] && ps -p "$OTHER_PID" -o command= | grep -q "update-all-packages"; then
        echo "✗ Another update is already running (PID $OTHER_PID). Try again when it has finished."
        exit 75
    fi
    rm -f "$LOCK_FILE"
    take_lock || { echo "✗ Could not create $LOCK_FILE"; exit 75; }
fi
trap 'unpin_temporary 2>/dev/null; rm -f "$LOCK_FILE"' EXIT

# Initialize
mkdir -p "$TEMP_DIR"
> "$SUMMARY_FILE"
rm -rf "$TEMP_DIR"/*
START_TIME=$(date +%s)
UPDATED_PACKAGES_FILE="$TEMP_DIR/updated_packages.txt"
> "$UPDATED_PACKAGES_FILE"

# Track updated packages for history
# record_update <manager> <package> [old version] [new version]
record_update() {
    printf '%s:%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> "$UPDATED_PACKAGES_FILE"
}

# value_of <name> <"name value" lines>
value_of() {
    awk -v name="$1" '$1 == name { print $2; exit }' <<< "$2"
}

# record_changes <manager> <before> <after>: both are "name version" lines.
# Records every package whose version changed and counts them in CHANGED.
record_changes() {
    local name new old
    CHANGED=0
    while read -r name new; do
        [ -n "$name" ] || continue
        old=$(value_of "$name" "$2")
        if [ -n "$old" ] && [ "$old" != "$new" ]; then
            record_update "$1" "$name" "$old" "$new"
            log "    ${PKG} ${DIM}$name $old → $new${RESET}"
            CHANGED=$((CHANGED + 1))
        fi
    done <<< "$3"
}

# Installed global packages as "name version" lines
yarn_versions() {
    (set -o pipefail
     timeout 60 yarn global list --depth=0 2>/dev/null |
         sed -n 's/^info "\(.*\)@\([^@"]*\)".*/\1 \2/p')
}

pnpm_versions() {
    (set -o pipefail
     # JavaScript for Automation reads the JSON; every Mac has it
     timeout 60 pnpm list -g --depth=0 --json 2>/dev/null | /usr/bin/osascript -l JavaScript -e '
ObjC.import("Foundation")
const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
JSON.parse($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js)
    .flatMap(project => Object.entries(project.dependencies || {}))
    .map(([name, info]) => name + " " + (info.version || ""))
    .join("\n")' | sed '/^$/d')
}

pipx_versions() {
    (set -o pipefail; timeout 60 pipx list --short 2>/dev/null | awk 'NF == 2')
}

# ---- Waiting updates, shown on the dashboard
# set_pending <manager> <lines of "name<TAB>installed<TAB>available">
set_pending() {
    mkdir -p "$PENDING_DIR"
    printf '%s\n' "$2" | grep -v '^$' > "$PENDING_DIR/$1.tmp"
    mv "$PENDING_DIR/$1.tmp" "$PENDING_DIR/$1"
}

# only_names <pending lines> <names, one per line>
only_names() {
    awk -F'\t' 'NR == FNR { wanted[$0] = 1; next } $1 != "" && wanted[$1]' \
        <(printf '%s\n' "$2") <(printf '%s\n' "$1")
}

# "name (installed) < new" (casks use !=) to pending lines
brew_pending() {
    sed -nE 's/^([^ ]+) \((.*)\) (<|!=) ([^ ]+).*/\1\t\2\t\4/p'
}

# Every real run keeps its own log for the dashboard
if ! $DRY_RUN; then
    mkdir -p "$RUN_LOG_DIR"
    RUN_LOG="$RUN_LOG_DIR/$(date '+%Y%m%d-%H%M%S')-$$.log"
    : > "$RUN_LOG"
    ls "$RUN_LOG_DIR" | sort -r | tail -n +$((MAX_HISTORY + 1)) | while read -r old_log; do rm -f "$RUN_LOG_DIR/$old_log"; done
fi

# Colors and symbols (only for interactive)
if $INTERACTIVE; then
    BOLD='\033[1m'
    DIM='\033[2m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    RED='\033[0;31m'
    RESET='\033[0m'
    CHECK="${GREEN}✓${RESET}"
    CROSS="${RED}✗${RESET}"
    ARROW="${YELLOW}→${RESET}"
    PKG="${CYAN}●${RESET}"
else
    BOLD='' DIM='' GREEN='' YELLOW='' BLUE='' CYAN='' RED='' RESET=''
    CHECK="[ok]" CROSS="[x]" ARROW="->" PKG="*"
fi

log() {
    echo -e "$1"
    echo -e "$1" | sed $'s/\033\\[[0-9;]*m//g' >> "$RUN_LOG"
}

# Spinner for long-running operations
SPINNER_PID=""
start_spinner() {
    if $INTERACTIVE; then
        local msg="$1"
        (
            local spin='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
            local i=0
            while true; do
                printf "\r  ${CYAN}${spin:$i:1}${RESET} ${DIM}%s${RESET}" "$msg"
                i=$(( (i + 1) % ${#spin} ))
                sleep 0.1
            done
        ) &
        SPINNER_PID=$!
    fi
}

stop_spinner() {
    if [ -n "$SPINNER_PID" ]; then
        kill "$SPINNER_PID" 2>/dev/null
        wait "$SPINNER_PID" 2>/dev/null
        printf "\r\033[K"
        SPINNER_PID=""
    fi
}

trap 'stop_spinner; exit 130' INT TERM

log_section() {
    if $INTERACTIVE; then
        log "\n${BOLD}${BLUE}▸ $1${RESET}"
    else
        log "\n[$1]"
    fi
}

status_ok() {
    log "  ${CHECK} $1"
}

status_update() {
    log "  ${ARROW} $1"
}

status_error() {
    log "  ${CROSS} $1"
}

add_summary() {
    echo "$1" >> "$SUMMARY_FILE"
}

# Managers that had a problem during this run
FAILED_MANAGERS=()

# fail <manager> <label> <message> [command output]
fail() {
    status_error "$3"
    if [ -n "$4" ]; then
        echo "$4" | tail -n 15 | sed 's/^/      /'
        echo "$4" | tail -n 15 | sed 's/^/      /' >> "$RUN_LOG"
    fi
    if [[ " ${FAILED_MANAGERS[*]} " != *" $1 "* ]]; then
        FAILED_MANAGERS+=("$1")
        add_summary "$2: failed"
    fi
}

# check_failed <manager> <label>: reports a failed update check
check_failed() {
    [ -f "$TEMP_DIR/$1_check_failed" ] || return 1
    fail "$1" "$2" "Could not check for updates" "$(cat "$TEMP_DIR/$1_check_failed")"
}

# ---- Held packages: listed in HOLD_FILE and left at their current version
NL=$'\n'

held_names() {
    [ -f "$HOLD_FILE" ] && sed -n "s/^$1://p" "$HOLD_FILE"
}

# Python package names ignore case and treat "-", "_" and "." alike
normalize() {
    case $1 in
        pip|pipx) tr 'A-Z_.' 'a-z--' ;;
        *) cat ;;
    esac
}

is_held() {
    held_names "$1" | normalize "$1" | grep -qxF -- "$(echo "$2" | normalize "$1")"
}

# Package name from one line of a manager's "outdated" list
name_of() {
    case $1 in
        mas) cut -d'(' -f1 | sed 's/^ *[0-9]* *//; s/ *$//' ;;
        npm|gem) awk '{print $1}' ;;
        *) cat ;;
    esac
}

# filter_held <manager> <outdated lines>: sets KEPT to the lines that may be upgraded
filter_held() {
    local line name held=""
    KEPT="$2"
    [ -n "$(held_names "$1")" ] || return 0
    KEPT=""
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        name=$(echo "$line" | name_of "$1")
        if is_held "$1" "$name"; then
            held="${held:+$held, }$name"
        else
            KEPT="${KEPT:+$KEPT$NL}$line"
        fi
    done <<< "$2"
    [ -n "$held" ] && log "  ${ARROW} Held back: $held"
}

# Held formulae are pinned during the upgrade, so dependencies cannot move them
TEMP_PINS=()
pin_held_brew() {
    local name pinned
    pinned=$(brew list --pinned 2>/dev/null)
    while read -r name; do
        [ -n "$name" ] || continue
        echo "$pinned" | grep -qxF -- "$name" && continue
        brew pin "$name" >/dev/null 2>&1 </dev/null && TEMP_PINS+=("$name")
    done <<< "$(held_names brew)"
}

unpin_temporary() {
    local name
    for name in "${TEMP_PINS[@]}"; do
        brew unpin "$name" >/dev/null 2>&1
    done
    TEMP_PINS=()
}

# Detect available package managers
detect_managers

# Filter managers if --only is specified
declare -a MANAGERS=()
if [ -n "$ONLY_MANAGERS" ]; then
    IFS=',' read -ra REQUESTED <<< "$ONLY_MANAGERS"
    for req in "${REQUESTED[@]}"; do
        req=$(echo "$req" | tr -d ' ')  # trim spaces
        if [[ " ${ALL_MANAGERS[*]} " =~ " $req " ]]; then
            MANAGERS+=("$req")
        else
            if command -v "$req" &>/dev/null || [ "$req" = "pip" ]; then
                echo "Warning: $req is not installed, skipping"
            else
                echo "Warning: Unknown manager '$req', skipping"
            fi
        fi
    done
    if [ ${#MANAGERS[@]} -eq 0 ]; then
        echo "Error: No valid managers specified"
        exit 1
    fi
else
    MANAGERS=("${ALL_MANAGERS[@]}")
fi

# Header
if $INTERACTIVE; then
    clear
    log "${BOLD}╭─────────────────────────────────────╮${RESET}"
    if $CHECK_ONLY; then
        log "${BOLD}│${RESET}   ${CYAN}📦 Package Updater${RESET} ${DIM}(check only)${RESET} ${BOLD}│${RESET}"
    elif $DRY_RUN; then
        log "${BOLD}│${RESET}    ${CYAN}📦 Package Updater${RESET} ${DIM}(dry run)${RESET}   ${BOLD}│${RESET}"
    else
        log "${BOLD}│${RESET}       ${CYAN}📦 Package Updater${RESET}            ${BOLD}│${RESET}"
    fi
    log "${BOLD}╰─────────────────────────────────────╯${RESET}"
    log "${DIM}$(date '+%A, %B %d %Y at %H:%M')${RESET}"
    if [ -n "$ONLY_MANAGERS" ]; then
        log "${DIM}Updating: ${MANAGERS[*]}${RESET}"
    else
        log "${DIM}Found: ${MANAGERS[*]}${RESET}"
    fi
else
    log "========================================"
    log "Package Update - $(date)"
    $DRY_RUN && log "CHECK ONLY MODE"
    [ -n "$ONLY_MANAGERS" ] && log "Managers: ${MANAGERS[*]}"
    log "========================================"
fi

# Phase 1: Check for updates in parallel
if $INTERACTIVE; then
    log "\n${DIM}Checking for updates...${RESET}"
    start_spinner "Scanning packages"
fi

# Run checks in parallel, tracking PIDs
declare -a CHECK_PIDS=()

if command -v brew &>/dev/null; then
    (
        export HOMEBREW_NO_AUTO_UPDATE=1
        export NONINTERACTIVE=1
        # Skip brew update if it ran in the last hour
        BREW_CACHE="$HOME/.local/logs/brew_last_update"
        if [ ! -f "$BREW_CACHE" ] || [ $(($(date +%s) - $(cat "$BREW_CACHE" 2>/dev/null || echo 0))) -gt 3600 ]; then
            if OUT=$(timeout 60 brew update 2>&1); then
                date +%s > "$BREW_CACHE"
            else
                echo "brew update failed: $OUT" > "$TEMP_DIR/brew_check_failed"
            fi
        fi
        timeout 30 brew outdated 2>"$TEMP_DIR/brew_err" > "$TEMP_DIR/brew_outdated" ||
            cat "$TEMP_DIR/brew_err" >> "$TEMP_DIR/brew_check_failed"
        timeout 30 brew outdated --verbose 2>/dev/null > "$TEMP_DIR/brew_verbose"
        # Apps that update themselves are only listed when asked for explicitly
        timeout 30 brew outdated --cask --greedy-auto-updates --verbose 2>"$TEMP_DIR/casks_err" \
            > "$TEMP_DIR/casks_all" || cp "$TEMP_DIR/casks_err" "$TEMP_DIR/casks_check_failed"
    ) &
    CHECK_PIDS+=($!)
fi

if command -v mas &>/dev/null; then
    (
        timeout 30 mas outdated 2>"$TEMP_DIR/mas_err" > "$TEMP_DIR/mas_outdated" ||
            cp "$TEMP_DIR/mas_err" "$TEMP_DIR/mas_check_failed"
        # The apps mas can see: without any, "nothing outdated" proves nothing
        timeout 30 mas list 2>>"$TEMP_DIR/mas_err" > "$TEMP_DIR/mas_list"
    ) &
    CHECK_PIDS+=($!)
fi

if usable pip3; then
    (
        if timeout 60 pip3 list --outdated 2>"$TEMP_DIR/pip_err" > "$TEMP_DIR/pip_raw"; then
            tail -n +3 "$TEMP_DIR/pip_raw" | awk '{print $1}' | grep -Ev '^(pip|wheel|setuptools)$' > "$TEMP_DIR/pip_outdated"
        else
            cp "$TEMP_DIR/pip_err" "$TEMP_DIR/pip_check_failed"
        fi
    ) &
    CHECK_PIDS+=($!)
fi

if command -v npm &>/dev/null; then
    (
        timeout 30 npm outdated -g 2>"$TEMP_DIR/npm_err" > "$TEMP_DIR/npm_raw"
        RC=$?
        # npm exits 1 when something is outdated, so only an empty result is an error
        if [ $RC -eq 124 ] || { [ $RC -ne 0 ] && [ ! -s "$TEMP_DIR/npm_raw" ]; }; then
            cp "$TEMP_DIR/npm_err" "$TEMP_DIR/npm_check_failed"
        else
            tail -n +2 "$TEMP_DIR/npm_raw" > "$TEMP_DIR/npm_outdated"
        fi
    ) &
    CHECK_PIDS+=($!)
fi

if command -v pipx &>/dev/null; then
    (
        timeout 15 pipx list 2>&1 | grep "invalid interpreter" | grep -oE "package [^ ]+" | cut -d' ' -f2 > "$TEMP_DIR/pipx_broken"
        timeout 15 pipx list --short 2>/dev/null > "$TEMP_DIR/pipx_list"
    ) &
    CHECK_PIDS+=($!)
fi

if [[ " ${MANAGERS[*]} " =~ " macos " ]]; then
    (
        # Only lists updates; installing them is left to System Settings
        OUT=$(timeout 120 softwareupdate -l 2>&1)
        RC=$?
        echo "$OUT" > "$TEMP_DIR/macos_raw"
        if [ $RC -ne 0 ] || ! echo "$OUT" | grep -qE 'No new software available|^ *\* '; then
            echo "$OUT" > "$TEMP_DIR/macos_check_failed"
        fi
    ) &
    CHECK_PIDS+=($!)
fi

# Wait only for check jobs, not the spinner
for pid in "${CHECK_PIDS[@]}"; do
    wait "$pid" 2>/dev/null
done

stop_spinner

# Phase 2: Display and perform updates
export HOMEBREW_NO_AUTO_UPDATE=1
export NONINTERACTIVE=1

# Homebrew
if [[ " ${MANAGERS[*]} " =~ " brew " ]]; then
    log_section "Homebrew"
    check_failed brew "Homebrew"
    filter_held brew "$(cat "$TEMP_DIR/brew_outdated" 2>/dev/null)"
    BREW_OUTDATED="$KEPT"
    BREW_PENDING=$(only_names "$(brew_pending < "$TEMP_DIR/brew_verbose" 2>/dev/null)" "$BREW_OUTDATED")
    if [ -n "$BREW_OUTDATED" ]; then
        BREW_COUNT=$(echo "$BREW_OUTDATED" | wc -l | tr -d ' ')
        if $DRY_RUN; then
            status_update "Would upgrade $BREW_COUNT packages:"
        else
            status_update "Upgrading $BREW_COUNT packages..."
        fi
        if $INTERACTIVE; then
            echo "$BREW_OUTDATED" | while read -r pkg; do log "    ${PKG} ${DIM}$pkg${RESET}"; done
        else
            echo "$BREW_OUTDATED"
            echo "$BREW_OUTDATED" >> "$RUN_LOG"
        fi
        if $DRY_RUN; then
            set_pending brew "$BREW_PENDING"
            add_summary "Homebrew: $BREW_COUNT packages"
        else
            start_spinner "Installing updates"
            BREW_BEFORE=$(brew list --versions 2>/dev/null | awk '{print $1, $NF}')
            if [ -n "$(held_names brew)" ]; then
                # Upgrade by name, which also leaves held casks alone
                pin_held_brew
                BREW_NAMES=$(echo "$BREW_OUTDATED" | grep -vxF -f <(brew list --pinned 2>/dev/null))
                BREW_OUTPUT=""
                BREW_STATUS=0
                if [ -n "$BREW_NAMES" ]; then
                    BREW_OUTPUT=$(brew upgrade $BREW_NAMES 2>&1)
                    BREW_STATUS=$?
                fi
            else
                BREW_OUTPUT=$(brew upgrade 2>&1)
                BREW_STATUS=$?
            fi
            brew cleanup >/dev/null 2>&1
            # Only packages that are no longer outdated were really upgraded
            BREW_STILL=$(brew outdated 2>/dev/null)
            BREW_RECHECK=$?
            BREW_PINNED=$(brew list --pinned 2>/dev/null)
            unpin_temporary
            BREW_AFTER=$(brew list --versions 2>/dev/null | awk '{print $1, $NF}')
            stop_spinner
            BREW_DONE=0
            BREW_LEFT=""
            if [ $BREW_RECHECK -eq 0 ]; then
                while read -r pkg; do
                    if echo "$BREW_PINNED" | grep -qxF -- "$pkg"; then
                        continue
                    elif echo "$BREW_STILL" | grep -qxF -- "$pkg"; then
                        BREW_LEFT="$BREW_LEFT $pkg"
                    else
                        record_update "brew" "$pkg" "$(value_of "${pkg##*/}" "$BREW_BEFORE")" \
                            "$(value_of "${pkg##*/}" "$BREW_AFTER")"
                        BREW_DONE=$((BREW_DONE + 1))
                    fi
                done <<< "$BREW_OUTDATED"
            fi
            [ $BREW_DONE -gt 0 ] && add_summary "Homebrew: $BREW_DONE packages"
            if [ $BREW_RECHECK -eq 0 ]; then
                set_pending brew "$(only_names "$BREW_PENDING" "$(echo $BREW_LEFT | tr ' ' '\n')")"
            fi
            if [ $BREW_RECHECK -ne 0 ]; then
                fail brew "Homebrew" "Could not verify the upgrade" "$BREW_OUTPUT"
            elif [ -n "$BREW_LEFT" ]; then
                fail brew "Homebrew" "Not upgraded:$BREW_LEFT" "$BREW_OUTPUT"
            elif [ $BREW_STATUS -ne 0 ]; then
                fail brew "Homebrew" "brew upgrade reported an error" "$BREW_OUTPUT"
            fi
        fi
    elif [ ! -f "$TEMP_DIR/brew_check_failed" ]; then
        status_ok "Up to date"
        add_summary "Homebrew: up to date"
        set_pending brew ""
    fi

    # Apps with their own updater: reported, never upgraded here
    if ! check_failed casks "Self-updating apps"; then
        SELF=$(brew_pending < "$TEMP_DIR/casks_all" 2>/dev/null)
        SELF_NAMES=$(echo "$SELF" | cut -f1 | grep -vxF -f <(cut -d' ' -f1 "$TEMP_DIR/brew_outdated" 2>/dev/null))
        filter_held brew "$SELF_NAMES"
        SELF=$(only_names "$SELF" "$KEPT")
        set_pending brew-apps "$SELF"
        if [ -n "$SELF" ]; then
            status_update "Newer versions of self-updating apps (update inside the app):"
            echo "$SELF" | while IFS=$'\t' read -r name old new; do
                log "    ${PKG} ${DIM}$name $old → $new${RESET}"
            done
        fi
    fi
fi

# Mac App Store (only upgrade in interactive mode - requires password)
if [[ " ${MANAGERS[*]} " =~ " mas " ]]; then
    log_section "Mac App Store"
    check_failed mas "App Store"
    filter_held mas "$(cat "$TEMP_DIR/mas_outdated" 2>/dev/null)"
    MAS_OUTDATED="$KEPT"
    MAS_PENDING=$(echo "$MAS_OUTDATED" | sed -nE 's/^ *[0-9]+ +(.*[^ ]) +\((.*) -> (.*)\) *$/\1\t\2\t\3/p')
    MAS_IDS=""
    [ -n "$(held_names mas)" ] && MAS_IDS=$(echo "$MAS_OUTDATED" | awk '{print $1}')
    if [ -n "$MAS_OUTDATED" ]; then
        MAS_COUNT=$(echo "$MAS_OUTDATED" | wc -l | tr -d ' ')
        MAS_NAMES=$(echo "$MAS_OUTDATED" | cut -d'(' -f1 | sed 's/^ *[0-9]* *//; s/ *$//')
        if $DRY_RUN; then
            status_update "Would upgrade $MAS_COUNT apps:"
        elif ! $INTERACTIVE || [ ! -t 0 ]; then
            # Upgrading needs a password, which only a Terminal can ask for
            if [ -n "$PACKAGE_UPDATER_APP" ]; then
                status_update "$MAS_COUNT apps have updates (install them in the App Store app)"
            else
                status_update "$MAS_COUNT apps have updates (run 'update' in Terminal to install)"
            fi
        else
            status_update "Upgrading $MAS_COUNT apps..."
        fi
        echo "$MAS_NAMES" | while read -r app_name; do log "    ${PKG} ${DIM}$app_name${RESET}"; done
        if $DRY_RUN; then
            set_pending mas "$MAS_PENDING"
            add_summary "App Store: $MAS_COUNT apps"
        elif ! $INTERACTIVE || [ ! -t 0 ]; then
            set_pending mas "$MAS_PENDING"
            add_summary "App Store: $MAS_COUNT apps need manual install"
        elif mas upgrade $MAS_IDS; then
            while IFS=$'\t' read -r app_name old new; do
                [ -n "$app_name" ] && record_update "mas" "$app_name" "$old" "$new"
            done <<< "$MAS_PENDING"
            set_pending mas ""
            add_summary "App Store: $MAS_COUNT apps"
        else
            set_pending mas "$MAS_PENDING"
            fail mas "App Store" "mas upgrade failed"
        fi
    elif [ ! -f "$TEMP_DIR/mas_check_failed" ] &&
        { [ ! -s "$TEMP_DIR/mas_list" ] || grep -q "not indexed in Spotlight" "$TEMP_DIR/mas_err"; }; then
        # mas finds apps through Spotlight and may see none or only some
        MAS_NOTE="Could not check: mas cannot see all your App Store apps (Spotlight may not have indexed them)"
        status_update "$MAS_NOTE"
        set_pending mas "!$MAS_NOTE"
        add_summary "App Store: not checked, manual install may be needed"
    elif [ ! -f "$TEMP_DIR/mas_check_failed" ]; then
        status_ok "Up to date"
        add_summary "App Store: up to date"
        set_pending mas ""
    fi
fi

# pip
if [[ " ${MANAGERS[*]} " =~ " pip " ]]; then
    log_section "pip"
    filter_held pip "$(cat "$TEMP_DIR/pip_outdated" 2>/dev/null | grep -v '^$')"
    PIP_OUTDATED="$KEPT"
    # Constraints stop other upgrades from moving a held package as a dependency
    PIP_ARGS=()
    if [ -n "$(held_names pip)" ]; then
        tail -n +3 "$TEMP_DIR/pip_raw" 2>/dev/null | while read -r name version _; do
            is_held pip "$name" && echo "$name==$version"
        done > "$TEMP_DIR/pip_constraints"
        [ -s "$TEMP_DIR/pip_constraints" ] && PIP_ARGS=(-c "$TEMP_DIR/pip_constraints")
    fi
    PIP_PENDING=$(only_names "$(tail -n +3 "$TEMP_DIR/pip_raw" 2>/dev/null | awk '{print $1 "\t" $2 "\t" $3}')" "$PIP_OUTDATED")
    if check_failed pip "pip"; then
        :
    elif [ -n "$PIP_OUTDATED" ]; then
        PIP_COUNT=$(echo "$PIP_OUTDATED" | wc -l | tr -d ' ')
        if $DRY_RUN; then
            status_update "Would upgrade $PIP_COUNT packages:"
        else
            status_update "Upgrading $PIP_COUNT packages..."
        fi
        if $INTERACTIVE; then
            echo "$PIP_OUTDATED" | while read -r pkg; do log "    ${PKG} ${DIM}$pkg${RESET}"; done
        fi
        if $DRY_RUN; then
            set_pending pip "$PIP_PENDING"
            add_summary "pip: $PIP_COUNT packages"
        else
            PIP_DONE=0
            PIP_LEFT=""
            PIP_MANAGED=false
            while read -r pkg; do
                start_spinner "Installing updates"
                PIP_OUTPUT=$(pip3 install -U -q "${PIP_ARGS[@]}" "$pkg" 2>&1 </dev/null)
                PIP_STATUS=$?
                stop_spinner
                if [ $PIP_STATUS -eq 0 ]; then
                    PIP_NEW=$(pip3 show "$pkg" 2>/dev/null </dev/null | sed -n 's/^Version: //p')
                    record_update "pip" "$pkg" "$(echo "$PIP_PENDING" | awk -F'\t' -v n="$pkg" '$1 == n {print $2}')" "$PIP_NEW"
                    PIP_DONE=$((PIP_DONE + 1))
                elif [[ "$PIP_OUTPUT" == *externally-managed-environment* ]]; then
                    # Homebrew's Python refuses this for every package; that is
                    # a setting of this Mac, not a failed update
                    PIP_MANAGED=true
                    break
                else
                    PIP_LEFT="${PIP_LEFT:+$PIP_LEFT$NL}$pkg"
                    fail pip "pip" "Could not upgrade $pkg" "$PIP_OUTPUT"
                fi
            done <<< "$PIP_OUTDATED"
            [ $PIP_DONE -gt 0 ] && add_summary "pip: $PIP_DONE packages"
            if $PIP_MANAGED; then
                PIP_NOTE="Not installed: this Python does not allow pip to change its packages"
                status_update "$PIP_NOTE"
                set_pending pip "!$PIP_NOTE$NL$PIP_PENDING"
                add_summary "pip: $PIP_COUNT packages need manual install"
            else
                set_pending pip "$(only_names "$PIP_PENDING" "$PIP_LEFT")"
            fi
        fi
    else
        status_ok "Up to date"
        add_summary "pip: up to date"
        set_pending pip ""
    fi
fi

# Ruby gems
if [[ " ${MANAGERS[*]} " =~ " gem " ]]; then
    log_section "RubyGems"
    if $DRY_RUN; then
        start_spinner "Checking gems"
        GEM_OUTDATED=$(gem outdated 2>/dev/null)
        GEM_STATUS=$?
        stop_spinner
        filter_held gem "$GEM_OUTDATED"
        GEM_OUTDATED="$KEPT"
        if [ $GEM_STATUS -ne 0 ]; then
            fail gem "RubyGems" "Could not check for updates"
        elif [ -n "$GEM_OUTDATED" ]; then
            set_pending gem "$(echo "$GEM_OUTDATED" | sed -nE 's/^([^ ]+) \((.*) < (.*)\)$/\1\t\2\t\3/p')"
            GEM_COUNT=$(echo "$GEM_OUTDATED" | wc -l | tr -d ' ')
            status_update "Would upgrade $GEM_COUNT gems:"
            if $INTERACTIVE; then
                echo "$GEM_OUTDATED" | while read -r line; do log "    ${PKG} ${DIM}$line${RESET}"; done
            fi
            add_summary "RubyGems: $GEM_COUNT gems"
        else
            status_ok "Up to date"
            add_summary "RubyGems: up to date"
            set_pending gem ""
        fi
    else
        GEM_BEFORE=$(gem outdated 2>/dev/null | sed -nE 's/^([^ ]+) \((.*) < .*/\1 \2/p')
        start_spinner "Updating gems"
        if [ -n "$(held_names gem)" ]; then
            # Update only the outdated gems that are not held
            GEM_LIST=$(gem outdated 2>"$TEMP_DIR/gem_err")
            GEM_STATUS=$?
            GEM_OUTPUT=$(cat "$TEMP_DIR/gem_err")
            if [ $GEM_STATUS -eq 0 ]; then
                stop_spinner
                filter_held gem "$GEM_LIST"
                GEM_NAMES=$(echo "$KEPT" | awk '{print $1}')
                GEM_OUTPUT=""
                if [ -n "$GEM_NAMES" ]; then
                    start_spinner "Updating gems"
                    GEM_OUTPUT=$(gem update $GEM_NAMES 2>&1)
                    GEM_STATUS=$?
                fi
            fi
        else
            GEM_OUTPUT=$(gem update 2>&1)
            GEM_STATUS=$?
        fi
        stop_spinner
        GEM_UPDATED=$(echo "$GEM_OUTPUT" | grep -c "Successfully installed" | tr -d '[:space:]')
        GEM_UPDATED=${GEM_UPDATED:-0}
        if [ "$GEM_UPDATED" -gt 0 ] 2>/dev/null; then
            status_update "$GEM_UPDATED gems updated"
            if $INTERACTIVE; then
                echo "$GEM_OUTPUT" | grep "Successfully installed" | sed 's/Successfully installed //' | while read -r pkg; do log "    ${PKG} ${DIM}$pkg${RESET}"; done
            else
                echo "$GEM_OUTPUT" | grep -E "^(Updating|Successfully)"
                echo "$GEM_OUTPUT" | grep -E "^(Updating|Successfully)" >> "$RUN_LOG"
            fi
            # "name-1.2.3" or "name-1.2.3-platform" to name and version
            echo "$GEM_OUTPUT" | sed -n 's/^Successfully installed //p' |
                sed -E 's/-([0-9]+(\.[0-9A-Za-z]+)+)(-.*)?$/ \1/' | while read -r name new; do
                record_update "gem" "$name" "$(value_of "$name" "$GEM_BEFORE")" "$new"
            done
            add_summary "RubyGems: $GEM_UPDATED gems"
        elif [ $GEM_STATUS -eq 0 ]; then
            status_ok "Up to date"
            add_summary "RubyGems: up to date"
        fi
        if [ $GEM_STATUS -ne 0 ]; then
            fail gem "RubyGems" "gem update failed" "$GEM_OUTPUT"
        else
            set_pending gem ""
        fi
    fi
fi

# npm
if [[ " ${MANAGERS[*]} " =~ " npm " ]]; then
    log_section "npm"
    filter_held npm "$(cat "$TEMP_DIR/npm_outdated" 2>/dev/null | grep -v '^$')"
    NPM_OUTDATED="$KEPT"
    NPM_PENDING=$(echo "$NPM_OUTDATED" | awk 'NF {print $1 "\t" $2 "\t" $4}')
    if check_failed npm "npm"; then
        :
    elif [ -n "$NPM_OUTDATED" ]; then
        NPM_COUNT=$(echo "$NPM_OUTDATED" | wc -l | tr -d ' ')
        if $DRY_RUN; then
            status_update "Would upgrade $NPM_COUNT packages:"
            echo "$NPM_OUTDATED" | awk '{print $1 " " $2 " → " $4}' | while read -r line; do log "    ${PKG} ${DIM}$line${RESET}"; done
            set_pending npm "$NPM_PENDING"
            add_summary "npm: $NPM_COUNT packages"
        else
            status_update "Upgrading $NPM_COUNT packages..."
            start_spinner "Installing updates"
            NPM_NAMES=""  # empty means everything
            [ -n "$(held_names npm)" ] && NPM_NAMES=$(echo "$NPM_OUTDATED" | awk '{print $1}')
            NPM_OUTPUT=$(npm update -g --no-fund $NPM_NAMES 2>&1)
            NPM_STATUS=$?
            NPM_STILL=$(timeout 30 npm outdated -g 2>/dev/null | tail -n +2 | awk '{print $1}')
            NPM_AFTER=$(npm ls -g --depth=0 --parseable --long 2>/dev/null |
                sed -nE 's/^.*:(.+)@([^@:]+)(:.*)?$/\1 \2/p')
            stop_spinner
            if [ $NPM_STATUS -ne 0 ]; then
                fail npm "npm" "npm update failed" "$NPM_OUTPUT"
            else
                NPM_DONE=0
                NPM_LEFT=""
                while read -r pkg; do
                    if echo "$NPM_STILL" | grep -qxF -- "$pkg"; then
                        NPM_LEFT="$NPM_LEFT $pkg"
                    else
                        record_update "npm" "$pkg" "$(echo "$NPM_PENDING" | awk -F'\t' -v n="$pkg" '$1 == n {print $2}')" \
                            "$(value_of "$pkg" "$NPM_AFTER")"
                        NPM_DONE=$((NPM_DONE + 1))
                    fi
                done <<< "$(echo "$NPM_OUTDATED" | awk '{print $1}')"
                [ $NPM_DONE -gt 0 ] && add_summary "npm: $NPM_DONE packages"
                set_pending npm "$(only_names "$NPM_PENDING" "$(echo $NPM_LEFT | tr ' ' '\n')")"
                [ -n "$NPM_LEFT" ] && fail npm "npm" "Not upgraded:$NPM_LEFT" "$NPM_OUTPUT"
            fi
        fi
    else
        status_ok "Up to date"
        add_summary "npm: up to date"
        set_pending npm ""
    fi
fi

# yarn
if [[ " ${MANAGERS[*]} " =~ " yarn " ]]; then
    log_section "yarn"
    YARN_BEFORE=$(yarn_versions)
    if [ $? -ne 0 ]; then
        fail yarn "yarn" "Could not list global packages"
    elif [ -z "$YARN_BEFORE" ]; then
        status_ok "No global packages"
        add_summary "yarn: no global packages"
    elif $DRY_RUN; then
        status_ok "Dry run not supported"
        add_summary "yarn: skipped (dry run)"
    else
        start_spinner "Checking packages"
        YARN_OUTPUT=$(timeout 60 yarn global upgrade 2>&1)
        YARN_STATUS=$?
        YARN_AFTER=$(yarn_versions)
        stop_spinner
        record_changes yarn "$YARN_BEFORE" "$YARN_AFTER"
        if [ $CHANGED -gt 0 ]; then
            status_update "$CHANGED packages upgraded"
            add_summary "yarn: $CHANGED packages"
        fi
        if [ $YARN_STATUS -ne 0 ]; then
            fail yarn "yarn" "yarn global upgrade failed" "$YARN_OUTPUT"
        elif [ $CHANGED -eq 0 ]; then
            status_ok "Up to date"
            add_summary "yarn: up to date"
        fi
    fi
fi

# pnpm
if [[ " ${MANAGERS[*]} " =~ " pnpm " ]]; then
    log_section "pnpm"
    # Disable Corepack download prompts
    export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
    PNPM_BEFORE=$(pnpm_versions)
    if [ $? -ne 0 ]; then
        fail pnpm "pnpm" "Could not list global packages"
    elif [ -z "$PNPM_BEFORE" ]; then
        status_ok "No global packages"
        add_summary "pnpm: no global packages"
    elif $DRY_RUN; then
        status_ok "Dry run not supported"
        add_summary "pnpm: skipped (dry run)"
    else
        start_spinner "Checking packages"
        PNPM_OUTPUT=$(timeout 60 pnpm update -g 2>&1)
        PNPM_STATUS=$?
        PNPM_AFTER=$(pnpm_versions)
        stop_spinner
        record_changes pnpm "$PNPM_BEFORE" "$PNPM_AFTER"
        if [ $CHANGED -gt 0 ]; then
            status_update "$CHANGED packages upgraded"
            add_summary "pnpm: $CHANGED packages"
        fi
        if [ $PNPM_STATUS -ne 0 ]; then
            fail pnpm "pnpm" "pnpm update failed" "$PNPM_OUTPUT"
        elif [ $CHANGED -eq 0 ]; then
            status_ok "Up to date"
            add_summary "pnpm: up to date"
        fi
    fi
fi

# pipx
if [[ " ${MANAGERS[*]} " =~ " pipx " ]]; then
    log_section "pipx"

    # Handle broken packages
    BROKEN=$(cat "$TEMP_DIR/pipx_broken" 2>/dev/null | grep -v '^$')
    if [ -n "$BROKEN" ] && ! $DRY_RUN; then
        status_update "Removing broken packages..."
        for pkg in $BROKEN; do
            is_held pipx "$pkg" && continue
            pipx uninstall "$pkg" >/dev/null 2>&1
        done
    fi

    if $DRY_RUN; then
        start_spinner "Checking packages"
        PIPX_LIST=$(cat "$TEMP_DIR/pipx_list" 2>/dev/null)
        stop_spinner
        if [ -n "$PIPX_LIST" ]; then
            PIPX_COUNT=$(echo "$PIPX_LIST" | wc -l | tr -d ' ')
            status_update "Would check $PIPX_COUNT apps"
            add_summary "pipx: $PIPX_COUNT apps to check"
        else
            status_ok "No apps installed"
            add_summary "pipx: no apps"
        fi
    else
        start_spinner "Upgrading apps"
        PIPX_ARGS=()
        PIPX_HELD=$(held_names pipx)
        if [ -n "$PIPX_HELD" ]; then
            PIPX_ARGS=(--skip)
            while read -r name; do [ -n "$name" ] && PIPX_ARGS+=("$name"); done <<< "$PIPX_HELD"
            stop_spinner
            log "  ${ARROW} Held back: $(echo $PIPX_HELD)"
            start_spinner "Upgrading apps"
        fi
        PIPX_BEFORE=$(pipx_versions)
        PIPX_OUTPUT=$(pipx upgrade-all "${PIPX_ARGS[@]}" 2>&1)
        PIPX_STATUS=$?
        stop_spinner
        record_changes pipx "$PIPX_BEFORE" "$(pipx_versions)"
        if [ $CHANGED -gt 0 ]; then
            status_update "$CHANGED apps upgraded"
            add_summary "pipx: $CHANGED apps"
        fi
        if [ $PIPX_STATUS -ne 0 ]; then
            fail pipx "pipx" "Some packages could not be upgraded" "$PIPX_OUTPUT"
        elif [ $CHANGED -eq 0 ]; then
            status_ok "Up to date"
            add_summary "pipx: up to date"
        fi
    fi
fi

# macOS
if [[ " ${MANAGERS[*]} " =~ " macos " ]]; then
    log_section "macOS"
    if ! check_failed macos "macOS"; then
        # "Title: macOS X, Version: 1.2, Size: ..." to pending lines
        MACOS_PENDING=$(sed -nE 's/^.*Title: (.*), Version: ([^,]*),.*/\1\t\t\2/p' "$TEMP_DIR/macos_raw")
        set_pending macos "$MACOS_PENDING"
        if [ -n "$MACOS_PENDING" ]; then
            MACOS_COUNT=$(echo "$MACOS_PENDING" | wc -l | tr -d ' ')
            status_update "$MACOS_COUNT system updates available (install in System Settings):"
            echo "$MACOS_PENDING" | cut -f1,3 | tr '\t' ' ' | while read -r line; do log "    ${PKG} ${DIM}$line${RESET}"; done
            add_summary "macOS: $MACOS_COUNT updates need manual install"
        else
            status_ok "Up to date"
            add_summary "macOS: up to date"
        fi
    fi
fi

# Calculate duration
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))
if [ $DURATION -ge 60 ]; then
    DURATION_STR="$((DURATION / 60))m $((DURATION % 60))s"
else
    DURATION_STR="${DURATION}s"
fi

# Footer and summary
UPDATES=$(grep -v "up to date\|no global\|checked\|skipped\|no apps\|: failed\|manual install" "$SUMMARY_FILE")
MANUAL=$(grep "manual install" "$SUMMARY_FILE")
FAILED="${FAILED_MANAGERS[*]}"
if $INTERACTIVE; then
    log ""
    log "${BOLD}╭─────────────────────────────────────╮${RESET}"
    if [ -n "$FAILED" ]; then
        log "${BOLD}│${RESET}      ${RED}✗ Finished with errors${RESET}         ${BOLD}│${RESET}"
    elif $CHECK_ONLY; then
        log "${BOLD}│${RESET}          ${CYAN}Check Complete${RESET}             ${BOLD}│${RESET}"
    elif $DRY_RUN; then
        log "${BOLD}│${RESET}          ${CYAN}Preview Complete${RESET}           ${BOLD}│${RESET}"
    else
        log "${BOLD}│${RESET}             ${GREEN}✓ Complete${RESET}              ${BOLD}│${RESET}"
    fi
    log "${BOLD}╰─────────────────────────────────────╯${RESET}"
    if [ -n "$UPDATES" ]; then
        if $CHECK_ONLY; then
            log "${DIM}Updates available:${RESET}"
        elif $DRY_RUN; then
            log "${DIM}Would update:${RESET}"
        else
            log "${DIM}Updated:${RESET}"
        fi
        echo "$UPDATES" | while read -r line; do log "  ${ARROW} $line"; done
    elif [ -z "$FAILED$MANUAL" ]; then
        log "${DIM}All packages are up to date${RESET}"
    fi
    if [ -n "$MANUAL" ]; then
        log "${DIM}Waiting for you:${RESET}"
        echo "$MANUAL" | while read -r line; do log "  ${ARROW} $line"; done
    fi
    [ -n "$FAILED" ] && log "  ${CROSS} Failed: $FAILED"
    log "${DIM}Completed in ${DURATION_STR}${RESET}"
    log ""
else
    log "\n========================================"
    log "Update completed - $(date)"
    log "Duration: ${DURATION_STR}"
    [ -n "$FAILED" ] && log "Failed: $FAILED"
    log "========================================"
fi

# Save to history (skip for dry run)
if ! $DRY_RUN; then
    UPDATED_LIST=$(cat "$UPDATED_PACKAGES_FILE" 2>/dev/null | grep -v '^$')
    # grep -c already prints 0 when nothing matches; don't print a second 0
    TOTAL_UPDATED=$(echo "$UPDATED_LIST" | grep -c . || true)

    # Format packages as JSON array
    if [ -n "$UPDATED_LIST" ]; then
        ESCAPED=$(echo "$UPDATED_LIST" | sed 's/\\/\\\\/g; s/"/\\"/g')
        PACKAGES_JSON=$(echo "$ESCAPED" | awk -F'\t' '{printf "\"%s\",", $1}' | sed 's/,$//')
        VERSIONS_JSON=$(echo "$ESCAPED" | awk -F'\t' '$2 != "" || $3 != "" {printf "\"%s\":[\"%s\",\"%s\"],", $1, $2, $3}' | sed 's/,$//')
    else
        PACKAGES_JSON=""
        VERSIONS_JSON=""
    fi

    FAILED_JSON=""
    for manager in "${FAILED_MANAGERS[@]}"; do
        FAILED_JSON="${FAILED_JSON:+$FAILED_JSON,}\"$manager\""
    done

    MANAGERS_JSON=""
    for manager in "${MANAGERS[@]}"; do
        MANAGERS_JSON="${MANAGERS_JSON:+$MANAGERS_JSON,}\"$manager\""
    done

    # Append to history file (one JSON object per line for easy parsing)
    echo "{\"date\":\"$(date '+%Y-%m-%d %H:%M')\",\"duration\":\"${DURATION_STR}\",\"total_updated\":${TOTAL_UPDATED},\"packages\":[${PACKAGES_JSON}],\"versions\":{${VERSIONS_JSON}},\"failed\":[${FAILED_JSON}],\"managers\":[${MANAGERS_JSON}],\"log\":\"$(basename "$RUN_LOG")\"}" >> "$HISTORY_FILE"

    # Keep only the newest entries
    if [ -f "$HISTORY_FILE" ]; then
        tail -n "$MAX_HISTORY" "$HISTORY_FILE" > "$HISTORY_FILE.tmp" && mv "$HISTORY_FILE.tmp" "$HISTORY_FILE"
    fi
fi

# Cleanup temp files
rm -rf "$TEMP_DIR"

# Always show notification with summary (skip for dry run, and for the app,
# which shows its own)
if ! $DRY_RUN && [ -z "$PACKAGE_UPDATER_APP" ]; then
    if [ -n "$UPDATES" ]; then
        SUMMARY=$(echo "$UPDATES" | tr '\n' ', ' | sed 's/, $//')
        [ -n "$FAILED" ] && SUMMARY="Failed: $FAILED. $SUMMARY"
    elif [ -n "$FAILED" ]; then
        SUMMARY="Failed: $FAILED"
    elif [ -n "$MANUAL" ]; then
        SUMMARY=$(echo "$MANUAL" | tr '\n' ' ')
    else
        SUMMARY="All packages up to date"
    fi
    # A failed notification (e.g. no desktop session) must not fail the run
    terminal-notifier -title "Package Updates" -message "$SUMMARY" -open "https://update.local" 2>/dev/null || true
fi

# Non-zero exit when anything failed, so the dashboard and launchd can tell
[ -z "$FAILED" ]
