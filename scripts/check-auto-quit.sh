#!/bin/bash
# Tries quitting unused apps for real, on TextEdit. Run it on a Mac with nothing unsaved in TextEdit:
#   ./scripts/build-app.sh && ./scripts/check-auto-quit.sh
# It starts build/Swab.app and changes its settings while it runs, then puts them back.
# Quit Swab first if it is running.
# The last-window check needs Accessibility access for whatever starts this script,
# your terminal for example. Swab runs as its child and counts windows with that access,
# and the script closes TextEdit's window through System Events.
set -uo pipefail
cd "$(dirname "$0")/.."

SWAB=.build/release/swab
APP=build/Swab.app/Contents/MacOS/Swab
STORE="$HOME/Library/Application Support/Swab"
failures=0

DOC=$(mktemp -d)/check.txt
echo "swab check" > "$DOC"

textedit_pid() { pgrep -x TextEdit | head -n 1; }

# macOS has no timeout command. This stops a step that waits on a permission dialog.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

start_textedit() {
    open -a TextEdit "$DOC"
    sleep 4
    # Something else has to be in front, or TextEdit counts as in use.
    open -a Finder
    sleep 2
}

start_swab() {
    "$APP" > /dev/null 2>&1 &
    sleep "${1:-0}"
}

close_textedit_windows() {
    limit 20 osascript -e 'tell application "System Events" to tell process "TextEdit" to click (first button of window 1 whose subrole is "AXCloseButton")' > /dev/null
}

stop_swab() {
    pkill -x Swab 2> /dev/null
    sleep 1
}

expect_textedit_quit() {
    local label=$1 waited=0
    while [[ -n "$(textedit_pid)" && $waited -lt 30 ]]; do
        sleep 1
        waited=$((waited + 1))
    done
    if [[ -z "$(textedit_pid)" ]]; then
        echo "PASS  $label: TextEdit quit after ${waited}s"
    else
        echo "FAIL  $label: TextEdit is still running"
        failures=$((failures + 1))
        pkill -x TextEdit
    fi
}

stop_swab
pkill -x TextEdit 2> /dev/null
mkdir -p "$STORE"
cp "$STORE/auto-quit.json" "$STORE/auto-quit.json.before-check" 2> /dev/null

echo "== Quit when unused"
start_textedit
$SWAB unused off > /dev/null
$SWAB unused after 15m > /dev/null
$SWAB unused last-window off > /dev/null
$SWAB unused on > /dev/null
# Swab keeps an app's timer across its own restarts, so a state file that says
# TextEdit was last used 20 minutes ago makes it due as soon as Swab starts.
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
then=$(date -u -v-20M +%Y-%m-%dT%H:%M:%SZ)
cat > "$STORE/auto-quit-state.json" <<JSON
{"updatedAt": "$now", "agentPID": 1, "accessibilityGranted": false,
 "apps": [{"bundleID": "com.apple.TextEdit", "name": "TextEdit", "pid": $(textedit_pid), "lastUsed": "$then", "active": false}]}
JSON
start_swab
expect_textedit_quit "quit when unused"
$SWAB unused
stop_swab

echo "== Quit on last window"
$SWAB unused off > /dev/null
$SWAB unused last-window on > /dev/null
start_textedit
start_swab 6
$SWAB unused --json | grep accessibilityGranted
close_textedit_windows
expect_textedit_quit "quit on last window"
stop_swab

echo "== An excluded app stays open"
$SWAB unused exclude com.apple.TextEdit --last-window > /dev/null
start_textedit
start_swab 6
close_textedit_windows
sleep 8
if [[ -n "$(textedit_pid)" ]]; then
    echo "PASS  exclusion: TextEdit is still running"
else
    echo "FAIL  exclusion: TextEdit quit"
    failures=$((failures + 1))
fi
stop_swab
pkill -x TextEdit 2> /dev/null

# Put the settings back the way they were.
if [[ -f "$STORE/auto-quit.json.before-check" ]]; then
    mv "$STORE/auto-quit.json.before-check" "$STORE/auto-quit.json"
else
    rm -f "$STORE/auto-quit.json"
fi
exit $failures
