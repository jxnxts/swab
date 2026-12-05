#!/bin/bash
# Tries auto-quit for real, on TextEdit. Run it on a Mac with nothing unsaved in TextEdit:
#   ./scripts/build-app.sh && ./scripts/check-auto-quit.sh
# It starts build/Swab.app with its own settings folder state, so quit Swab first if it is running.
# The last-window check needs Accessibility access for whatever starts this script.
set -uo pipefail
cd "$(dirname "$0")/.."

SWAB=.build/release/swab
APP=build/Swab.app/Contents/MacOS/Swab
STORE="$HOME/Library/Application Support/Swab"
failures=0

textedit_pid() { pgrep -x TextEdit | head -n 1; }

start_textedit() {
    open -a TextEdit
    sleep 3
    osascript -e 'tell application "TextEdit" to if (count of documents) is 0 then make new document' > /dev/null
    sleep 1
    # Something else has to be in front, or TextEdit counts as in use.
    osascript -e 'tell application "Finder" to activate'
    sleep 2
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

echo "== Idle quit"
start_textedit
$SWAB autoquit off > /dev/null
$SWAB autoquit after 15m > /dev/null
$SWAB autoquit last-window off > /dev/null
$SWAB autoquit on > /dev/null
# Swab keeps an app's timer across its own restarts, so a state file that says
# TextEdit was last used 20 minutes ago makes it due as soon as Swab starts.
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
then=$(date -u -v-20M +%Y-%m-%dT%H:%M:%SZ)
cat > "$STORE/auto-quit-state.json" <<JSON
{"updatedAt": "$now", "agentPID": 1, "accessibilityGranted": false,
 "apps": [{"bundleID": "com.apple.TextEdit", "name": "TextEdit", "pid": $(textedit_pid), "lastUsed": "$then", "active": false}]}
JSON
"$APP" &
expect_textedit_quit "idle quit"
$SWAB autoquit
stop_swab

echo "== Last-window quit"
$SWAB autoquit off > /dev/null
$SWAB autoquit last-window on > /dev/null
start_textedit
"$APP" &
sleep 6
$SWAB autoquit --json | grep accessibilityGranted
osascript -e 'tell application "TextEdit" to close every window saving no'
expect_textedit_quit "last-window quit"
stop_swab

echo "== An excluded app stays open"
$SWAB autoquit exclude com.apple.TextEdit --last-window > /dev/null
start_textedit
"$APP" &
sleep 6
osascript -e 'tell application "TextEdit" to close every window saving no'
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
