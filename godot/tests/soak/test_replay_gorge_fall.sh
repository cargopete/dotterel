#!/usr/bin/env bash
# Soak `player-fell`, seed 136 frame 105593: the player goes through the terrain in the western river
# gorge. A hand-made walk to the same place did not reproduce it, so this replays the seed (about 80 s).
# Exits 1 while the fall still happens. A change to the map or the movement can make the replay miss it.
cd "$(dirname "$0")/../.."
data=$(mktemp -d)
log=$data/replay.log
XDG_DATA_HOME=$data timeout -k 10 600 godot --headless --audio-driver Dummy --fixed-fps 60 \
    -s res://tests/soak.gd -- --seed=136 --stop=105700 >"$log" 2>&1
grep -q '^state frame=105700 ' "$log" || { echo "FAIL  replay did not finish, see $log"; exit 2; }
if line=$(grep -m1 '^FINDING player-fell' "$log"); then
    echo "FAIL  $line"
    rm -rf "$data"
    exit 1
fi
echo "ok    seed 136 ran to frame 105700 without a fall"
rm -rf "$data"
