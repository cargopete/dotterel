#!/bin/sh
# Co-op soak (issue #48): seeded two-pad runs, then every failing test it has found. Exits 1 while
# there is a fault. Needs the debug bridge built and the project imported.
#   tests/soak_coop/run.sh                      seeds 1 2 3 4, 20 game minutes each
#   SEEDS="7" MINUTES=40 tests/soak_coop/run.sh
#   CORES=0-3 ...                               cores it may use (default 0-5)
# Replay one seed with the whole action log: see bot.gd, --trace.
cd "$(dirname "$0")/../.." || exit 1
exec 9>"${TMPDIR:-/tmp}/dotterel-soak.lock"
if ! flock -n 9 || pgrep -f '^godot .*res://tests/soak[^ ]*\.gd' >/dev/null; then
	echo "another soak is running; not starting a second" >&2
	exit 2
fi
cap() { taskset -c "${CORES:-0-5}" nice -n 10 "$@"; }
fail=0
# First that the detectors can still see: a clean soak from a blind bot means nothing.
echo "== detectors"
d=$(mktemp -d)
out=$(XDG_DATA_HOME=$d cap timeout 600 godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak_coop/selftest.gd 2>&1) || fail=1
printf '%s\n' "$out" | grep -E "^(ok|FAIL)|silent|SCRIPT ERROR"
rm -rf "$d"
for seed in ${SEEDS:-1 2 3 4}; do
	d=$(mktemp -d)
	log=${LOGS:-$d}/soak-coop-$seed.log
	echo "== seed $seed"
	XDG_DATA_HOME=$d cap timeout 1800 godot --headless --audio-driver Dummy --fixed-fps 60 \
		-s res://tests/soak_coop/bot.gd -- --seed="$seed" --minutes="${MINUTES:-20}" >"$log" 2>&1 || fail=1
	grep -E "^(FAULT|    t=|STATS|COVER|STATE|RESULT)|SCRIPT ERROR" "$log"
	# A script error ends only its coroutine, and a crash prints no result: both are faults.
	grep -qE "SCRIPT ERROR|SHADER ERROR" "$log" && fail=1
	grep -q "^RESULT" "$log" || { echo "FAULT seed=$seed no result, see the log"; fail=1; }
	rm -rf "$d"
done
for t in tests/soak_coop/test_*.gd; do
	[ -e "$t" ] || continue
	d=$(mktemp -d)
	echo "== $t"
	out=$(XDG_DATA_HOME=$d cap timeout 300 godot --headless --audio-driver Dummy --fixed-fps 60 -s "res://$t" 2>&1) || fail=1
	printf '%s\n' "$out" | grep -E "^(ok|FAIL)|SCRIPT ERROR"
	printf '%s\n' "$out" | grep -q "SCRIPT ERROR" && fail=1
	rm -rf "$d"
done
exit $fail
