#!/bin/bash
# Takes pictures of the panel in English and Portuguese, for a pull request or the README.
#   ./scripts/build-app.sh && ./scripts/panel-screenshots.sh build/Swab.app shots
#   ./scripts/panel-screenshots.sh <Swab.app> <folder> --basic   for a build of an older commit
#
# It opens TextEdit, Calculator, Notes, Preview and Safari, so the list under
# Quit unused apps has something in it, and leaves them open. Both rules are
# turned on for the pictures and your own settings are put back at the end.
# Quit Swab first. --basic only uses the options every version of the app has.
set -uo pipefail

APP="${1:?the path of Swab.app}/Contents/MacOS/Swab"
OUT="${2:?the folder for the pictures}"
BASIC="${3:-}"
STORE="$HOME/Library/Application Support/Swab"

mkdir -p "$OUT" "$STORE"
OUT="$(cd "$OUT" && pwd)"
pkill -x Swab 2> /dev/null
cp "$STORE/auto-quit.json" "$STORE/auto-quit.json.before-pictures" 2> /dev/null

# macOS has no timeout command. This stops a picture that hangs.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

for app in TextEdit Calculator Notes Safari; do open -g -a "$app"; done
sleep 6
# Preview last and in front, so one app near the top of the list counts as in use.
open -a Preview
# Until the apps have finished opening, so the CPU ring shows a Mac at rest.
sleep 20

cat > "$STORE/auto-quit.json" <<JSON
{"idleQuit": true, "idleMinutes": 60, "lastWindowQuit": true,
 "idleExclusions": ["com.apple.Notes"],
 "lastWindowExclusions": ["com.apple.Music", "com.spotify.client", "com.apple.podcasts", "org.videolan.vlc", "com.apple.Notes"],
 "timerResets": {}}
JSON

# One app of the state file: bundle id, process name, minutes since it was last used.
entry() {
    local pid
    pid=$(pgrep -x "$2" | head -n 1)
    [[ -n "$pid" ]] || return
    echo "{\"bundleID\": \"$1\", \"name\": \"$2\", \"pid\": $pid, \"lastUsed\": \"$(date -u -v-"$3"M +%Y-%m-%dT%H:%M:%SZ)\", \"active\": false}"
}

# Swab keeps an app's timer across its own restarts, so a state file gives each
# app a different time left. Swab removes the file when it quits.
seed() {
    local apps
    apps=$( { entry com.apple.TextEdit TextEdit 7; entry com.apple.calculator Calculator 48;
              entry com.apple.Notes Notes 30; entry com.apple.Safari Safari 21; } | paste -sd, -)
    echo "{\"updatedAt\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\", \"agentPID\": 1, \"accessibilityGranted\": false, \"apps\": [$apps]}" \
        > "$STORE/auto-quit-state.json"
}

shot() {
    local name=$1
    shift
    seed
    limit 60 "$APP" --snapshot "$OUT/$name.png" "$@" > /dev/null 2>&1
    if [[ -s "$OUT/$name.png" ]]; then echo "saved $name.png"; else echo "FAILED $name.png"; fi
}

english=(-AppleLanguages "(en)")
portuguese=(-AppleLanguages "(pt-BR)")
# An older build has no --dark, but every app takes the appearance as a preference.
dark=(-AppleInterfaceStyle Dark)

if [[ "$BASIC" == "--basic" ]]; then
    shot quit-en "${dark[@]}" "${english[@]}" -openSection autoQuit
    shot quit-pt "${dark[@]}" "${portuguese[@]}" -openSection autoQuit
    shot quit-en-light "${english[@]}" -openSection autoQuit
    shot clean-en "${dark[@]}" "${english[@]}" -openSection targets
    shot processes-en "${dark[@]}" "${english[@]}" -openSection processes
else
    for language in en pt; do
        if [[ $language == en ]]; then follow=("${english[@]}"); else follow=("${portuguese[@]}"); fi
        shot "settings-$language" --dark "${follow[@]}" --settings
        shot "confirm-$language" --dark "${follow[@]}" --confirm-clean
        shot "closed-$language" --dark "${follow[@]}" -openSection none
        shot "processes-$language" --dark "${follow[@]}" -openSection processes
        shot "clean-$language" --dark "${follow[@]}" -openSection targets
        shot "quit-$language-light" --light "${follow[@]}" -openSection autoQuit
        shot "quit-$language" --dark "${follow[@]}" -openSection autoQuit
    done
    # English Mac, Portuguese picked in Settings.
    shot settings-pt-picked --dark "${english[@]}" -language pt-BR --settings
fi

if [[ -f "$STORE/auto-quit.json.before-pictures" ]]; then
    mv "$STORE/auto-quit.json.before-pictures" "$STORE/auto-quit.json"
else
    rm -f "$STORE/auto-quit.json"
fi
rm -f "$STORE/auto-quit-state.json"
ls -l "$OUT"
