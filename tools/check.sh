#!/usr/bin/env bash
# cargo tests, the gdext build, then the headless Godot smoke test and scripted playthrough.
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
report='^(ok|FAIL|ERROR|SCRIPT ERROR)|failure'
godot --headless -s res://tests/smoke.gd 2>&1 | grep -E "$report"
godot --headless --fixed-fps 60 -s res://tests/playthrough.gd 2>&1 | grep -E "$report"
