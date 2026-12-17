#!/usr/bin/env bash
# cargo tests, the gdext build, then the headless Godot smoke test.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo test -q -p sim
cargo build -q -p gd_bridge
cd godot
# Refreshes the class_name cache. Godot 4.7.2 once segfaulted leaving the headless editor
# after a successful import, hence the tolerance and the check that follows.
godot --headless --import >/dev/null 2>&1 || true
grep -q '"Bandit"' .godot/global_script_class_cache.cfg || { echo "import failed"; exit 1; }
godot --headless -s res://tests/smoke.gd 2>&1 | grep -E '^(ok|FAIL|ERROR|SCRIPT ERROR)|failure'
exit "${PIPESTATUS[0]}"
