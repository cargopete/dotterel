#!/usr/bin/env bash
# Scripted playthrough: avoid, fight and lose to the bandit. Needs the bridge built and the project
# imported (tools/check.sh does both). Usage: tools/playthrough.sh [still-dir]
# With a directory it renders under Xvfb with real mouse clicks and saves a still of each take.
set -euo pipefail
cd "$(dirname "$0")/.."
export XDG_DATA_HOME="$PWD/.godot-user"
# A fixed frame rate makes the run faster than real time and independent of the machine's speed.
run=(godot --path godot --fixed-fps 60 -s res://tests/playthrough.gd)
if [[ $# -gt 0 ]]; then
    mkdir -p "$1"
    dir=$(cd "$1" && pwd)
    rm -f "$dir"/playthrough_{avoid,fight,defeat}.png
    export LIBGL_ALWAYS_SOFTWARE=1
    run=(xvfb-run -a -s "-screen 0 1600x900x24" "${run[@]}" --rendering-method gl_compatibility -- "$dir")
else
    run+=(--headless)
fi
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
timeout 180s "${run[@]}" >"$log" 2>&1 || status=$?
grep -E '^(take|ok|FAIL|SCRIPT ERROR)|failure' "$log" || true
# Godot reports a script error and carries on, so an exit code of 0 is not enough.
if (( status != 0 )) || grep -q '^SCRIPT ERROR' "$log"; then
    echo "playthrough failed (exit $status), last lines:" >&2
    tail -n 20 "$log" >&2
    exit 1
fi
