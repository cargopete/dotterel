#!/usr/bin/env bash
# cargo tests, the gdext build, then the headless Godot smoke, quest, dialogue, journal, fight, steering,
# movement, day/night, loot, loot drop, co-op loot, cooking, per-player input, co-op state, state, ambusher, inn,
# desktop, save-file, split-screen, drop-in, per-player UI, downed and revive, give and shared rest, co-op seams,
# partner view, the map, interface, world contract and quest dead-end tests.
# `check.sh --scan-log FILE` only checks a saved Godot log for errors; gate.sh uses it too.
set -euo pipefail

# Godot reports a script error, carries on and can still exit 0, so every error line fails the run
# unless it matches here. These are engine resource leaks reported while Godot shuts down, after
# the game has finished. Add a line only for an error that a healthy build prints by design.
ALLOWED_ERRORS=(
    'Pages in use exist at exit in PagedAllocator: .*'
    '[0-9]+ resources still in use at exit \(run with --verbose for details\)\.'
    "[0-9]+ RID allocations of type '.*' were leaked at exit\."
    '[0-9]+ shaders of type .* were never freed'
    '(Buffer|Texture) with GL ID of [0-9]+: leaked [0-9]+ bytes\.'
)

# Further arguments are errors that this one log may also hold.
scan_log() {
    local log=$1 allowed bad
    shift
    [[ -r $log ]] || { echo "no log to scan: $log" >&2; return 1; }
    allowed=$(IFS='|'; all=("${ALLOWED_ERRORS[@]}" "$@"); echo "${all[*]}")
    bad=$(awk -v allowed="^ERROR: (${allowed//\\/\\\\})\$" '
        /^(USER )?(SCRIPT |SHADER )?ERROR:/ && $0 !~ allowed { show = 1; print; next }
        show && /^ +(at:|GDScript backtrace|\[)/ { print; next }
        { show = 0 }' "$log") || return 1
    [[ -z $bad ]] && return 0
    echo "errors in $log:" >&2
    head -n 30 <<<"$bad" >&2
    return 1
}

if [[ ${1:-} == --scan-log ]]; then
    scan_log "$2"
    exit
fi

# macOS has no `timeout`; Homebrew coreutils may install it as `gtimeout`. With neither, run unlimited.
# Usage: limit -k grace duration command...
limit() {
    local tool
    for tool in timeout gtimeout; do
        if command -v "$tool" >/dev/null; then
            "$tool" "$@"
            return
        fi
    done
    shift 3
    "$@"
}

cd "$(dirname "$0")/.."
# Keep Godot's user:// data (saves written by the smoke test) inside the checkout, so the
# smoke test also works where the home directory is read-only, such as a sandboxed worker.
export XDG_DATA_HOME="$PWD/.godot-user"
if [[ ${1:-} != --smoke-only ]]; then
    cargo test -q -p sim
    cargo build -q -p gd_bridge
fi
logs="$PWD/artifacts/logs"
mkdir -p "$logs"
cd godot
# Refreshes the class_name cache. Godot 4.7.2 once segfaulted leaving the headless editor
# after a successful import, hence the tolerance and the check that follows.
limit -k 10s 300s godot --headless --import >/dev/null 2>&1 || true
grep -q '"Bandit"' .godot/global_script_class_cache.cfg || { echo "import failed"; exit 1; }
# A script error stops the test's coroutine before it can quit(), leaving Godot running for ever.
# The fixed step makes the scripted runs repeatable and independent of the machine's speed.
# run NAME [expected error pattern...]
run() {
    local name=$1 limit=120s log="$logs/godot-${1//\//-}.log" status=0
    shift
    # Sweeps hundreds of ambush spots and saves: about 180 s on a loaded machine.
    [[ $name != world_contract ]] || limit=600s
    limit -k 10s "$limit" godot --headless --audio-driver Dummy --fixed-fps 60 \
        -s "res://tests/$name.gd" >"$log" 2>&1 || status=$?
    # A suite that prints no result at all has not tested anything.
    grep -E '^(ok|FAIL)|failure' "$log" || { echo "$name printed no result" >&2; status=$((status ? status : 1)); }
    scan_log "$log" "$@" || { [[ $status != 0 ]] || status=1; }
    if (( status == 124 || status == 137 )); then
        echo "$name did not quit within $limit" >&2
    fi
    return "$status"
}
run smoke
run quests
run coop_state
run dialogue
run journal
run fight
run steering
run movement
run daynight
run loot
run loot_drops
run coop_loot
run cooking
run coop_input
run state
run ambusher
run inn
run desktop
run prompt
# This one loads a missing and a truncated save on purpose.
run saves 'load failed: No such file or directory \(os error 2\)' 'load failed: decode: .*'
run coop_split
run coop_join
run coop_couch
run coop_ui_focus
run coop_solo_fixes
run coop_quests
run coop_downed
run coop_share
run coop_seams
run coop_edges
run coop_items
# Found by the co-op soak: two identical pads back after both dropped are claimed, not guessed.
run soak_coop/test_pads_swap_after_both_drop
run coop_view
run map
run ui
run world_contract
# Quest dead ends, one game per file so that one cannot leave state for the next.
for test in tests/deadends/test_*.gd; do
    [[ -e $test ]] || continue
    name=${test#tests/}
    run "${name%.gd}"
done
# One file per fault under tests/faults, so that a fix and its test can be dropped together.
for test in tests/faults/test_*.gd; do
    [[ -e $test ]] || continue
    name=${test#tests/}
    run "${name%.gd}"
done
run soak/test_wake_on_hillside
run soak/test_ambushers_return
run soak/test_wake_beside_loaded_bandit
run soak/test_trapped_under_bridge
run soak/test_frozen_on_slope
run soak/test_bandit_falls_through
