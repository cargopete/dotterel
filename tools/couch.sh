#!/usr/bin/env bash
# Couch launch on the Mac: back up the save, build the bridge, check it is the one Godot will load,
# and start fullscreen. Written for macOS's bash 3.2.
#   tools/couch.sh [extra Godot options, e.g. --print-fps] [-- game options, e.g. --half-scale=0.75]
#   docs/COUCH.md has the rest.
#   GODOT=/path/to/godot   COUCH_SCREEN=1 (the TV's screen number)
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH:/opt/homebrew/bin"

godot=${GODOT:-$(command -v godot || echo /Applications/Godot.app/Contents/MacOS/Godot)}
[ -x "$godot" ] || { echo "No Godot at $godot. Set GODOT=/path/to/godot." >&2; exit 1; }
version=$("$godot" --version)
case "$version" in
    4.7.*) ;;
    *) echo "Godot 4.7.x is needed: $godot is $version." >&2; exit 1 ;;
esac

# Before anything can touch it, copy the save folder (camp.ron and its backups) aside.
saves="$HOME/Library/Application Support/Godot/app_userdata/Dotterel"
if [ -f "$saves/camp.ron" ] || [ -f "$saves/camp.ron.bak" ]; then
    mkdir -p "$HOME/DotterelSaves"
    # Never into an earlier copy, even within the same second.
    copy=$(mktemp -d "$HOME/DotterelSaves/$(date +%Y%m%d-%H%M%S)-XXXX")
    cp -Rp "$saves/." "$copy/"
    echo "Save copied to $copy"
else
    echo "No save on this Mac yet, nothing to back up."
fi

git log -1 --oneline

# `godot --path` runs the editor binary, which loads the *debug* entry of the .gdextension: a
# --release build would go unused. Optimise the debug one instead, and build it where Godot looks.
CARGO_PROFILE_DEV_OPT_LEVEL=3 CARGO_TARGET_DIR="$PWD/target" cargo build -p gd_bridge

case "$(uname -s)" in
    Darwin) key=macos.debug ;;
    *) key="linux.debug.$(uname -m)" ;;
esac
library=$(sed -n "s|^$key *= *\"res://\.\./\(.*\)\"|\1|p" godot/dotterel.gdextension)
[ -n "$library" ] || { echo "No $key library in godot/dotterel.gdextension." >&2; exit 1; }
[ -f "$library" ] || { echo "Godot would load $PWD/$library, which the build did not make." >&2; exit 1; }
echo "Godot will load $PWD/$library"
ls -l "$library"

# Godot 4.7.2 has crashed on leaving a successful headless import, so check the result instead.
"$godot" --headless --path godot --import || true
grep -q '"Coop"' godot/.godot/global_script_class_cache.cfg \
    || { echo "The import failed." >&2; exit 1; }

options=(--path godot --fullscreen)
if [ -n "${COUCH_SCREEN:-}" ]; then
    options+=(--screen "$COUCH_SCREEN")
fi
# `--couch` is the game's own option and so goes after `--`, which your options may already hold.
separator=--
for argument in "$@"; do
    if [ "$argument" = "--" ]; then
        separator=
    fi
done
exec "$godot" "${options[@]}" "$@" $separator --couch
