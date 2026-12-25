#!/usr/bin/env bash
# run.sh: every soak test_*.gd, one line each. Exit 1 while any bug is present.
# Build first: cargo build -p gd_bridge, then godot --headless --import in godot/.
cd "$(dirname "$0")/../.."
export XDG_DATA_HOME="${XDG_DATA_HOME:-$PWD/../.godot-user}"
bad=0
for t in tests/soak/test_*.gd; do
    out=$(timeout -k 10 300 godot --headless --audio-driver Dummy --fixed-fps 60 -s "res://$t" 2>&1)
    s=$?
    (( s )) && bad=1
    printf '%-36s exit=%d %s\n' "$(basename "$t" .gd)" "$s" "$(grep -E '^(ok|FAIL)|SCRIPT ERROR' <<<"$out" | head -1)"
done
out=$(tests/soak/test_replay_gorge_fall.sh)
s=$?
(( s )) && bad=1
printf '%-36s exit=%d %s\n' test_replay_gorge_fall "$s" "${out:0:160}"
exit $bad
