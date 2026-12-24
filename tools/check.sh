#!/usr/bin/env bash
# cargo tests, the gdext build, then the headless Godot smoke, quest, dialogue, journal, fight, movement,
# day/night, loot, cooking, per-player input, co-op state, save-file and split-screen tests.
set -euo pipefail
cd "$(dirname "$0")/.."
# Keep Godot's user:// data (saves written by the smoke test) inside the checkout, so the
# smoke test also works where the home directory is read-only, such as a sandboxed worker.
export XDG_DATA_HOME="$PWD/.godot-user"
if [[ ${1:-} != --smoke-only ]]; then
    cargo test -q -p sim
    cargo build -q -p gd_bridge
fi
cd godot
# Refreshes the class_name cache. Godot 4.7.2 once segfaulted leaving the headless editor
# after a successful import, hence the tolerance and the check that follows.
godot --headless --import >/dev/null 2>&1 || true
grep -q '"Bandit"' .godot/global_script_class_cache.cfg || { echo "import failed"; exit 1; }
run() {
    godot --headless "$@" 2>&1 | grep -E '^(ok|FAIL|ERROR|SCRIPT ERROR)|failure'
    return "${PIPESTATUS[0]}"
}
run -s res://tests/smoke.gd
run -s res://tests/quests.gd
run -s res://tests/coop_state.gd
run --fixed-fps 60 -s res://tests/dialogue.gd
run --fixed-fps 60 -s res://tests/journal.gd
# A fixed step makes the scripted duels repeatable.
run --fixed-fps 60 -s res://tests/fight.gd
run --fixed-fps 60 -s res://tests/movement.gd
run --fixed-fps 60 -s res://tests/daynight.gd
run --fixed-fps 60 -s res://tests/loot.gd
run --fixed-fps 60 -s res://tests/cooking.gd
run --fixed-fps 60 -s res://tests/coop_input.gd
run --fixed-fps 60 -s res://tests/saves.gd
run --fixed-fps 60 -s res://tests/coop_split.gd
