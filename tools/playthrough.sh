#!/usr/bin/env bash
# Scripted playthrough: avoid, fight and lose to the bandit. Needs the bridge built and the project
# imported (tools/check.sh does both). Usage: tools/playthrough.sh [still-dir]
# With a directory it renders under Xvfb with real mouse clicks and saves a still of each take.
set -euo pipefail
cd "$(dirname "$0")/.."
export XDG_DATA_HOME="$PWD/.godot-user"
# A fixed frame rate makes the run faster than real time and independent of the machine's speed.
run=(godot --path godot --audio-driver Dummy --fixed-fps 60 -s res://tests/playthrough.gd)
if [[ $# -gt 0 ]]; then
    mkdir -p "$1"
    dir=$(cd "$1" && pwd)
    rm -f "$dir"/playthrough_{avoid,fight,defeat}.png
    export LIBGL_ALWAYS_SOFTWARE=1
    run=(xvfb-run -a -s "-screen 0 1600x900x24" "${run[@]}" --rendering-method gl_compatibility -- "$dir")
else
    run+=(--headless)
fi
# macOS has no `timeout`; Homebrew coreutils may install it as `gtimeout`. With neither, run unlimited.
for limit in timeout gtimeout; do
    if command -v "$limit" >/dev/null; then
        run=("$limit" 180s "${run[@]}")
        break
    fi
done
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
"${run[@]}" >"$log" 2>&1 || status=$?
grep -E '^(take|ok|FAIL|SCRIPT ERROR)|failure' "$log" || true
# Godot reports a script error and carries on, so an exit code of 0 is not enough.
if ! tools/check.sh --scan-log "$log" || (( status != 0 )); then
    echo "playthrough failed (exit $status), last lines:" >&2
    tail -n 20 "$log" >&2
    exit 1
fi
