#!/usr/bin/env bash
# Stage 1 review run: a scripted playthrough with vista captures (godot/tests/playthrough.gd).
# Usage: tools/playthrough.sh [--no-vistas] [vista-dir]   (default: artifacts/vistas/playthrough)
# Needs Rust and Godot 4.7.x; vistas also need Xvfb, xauth and Mesa. --no-vistas runs headless.
set -euo pipefail
cd "$(dirname "$0")/.."
export XDG_DATA_HOME="$PWD/.godot-user"
export XDG_CACHE_HOME="$XDG_DATA_HOME/cache"
export XDG_CONFIG_HOME="$XDG_DATA_HOME/config"

fail() {
    echo "FAIL playthrough: $*" >&2
    exit 1
}

vistas=1
if [[ ${1:-} == --no-vistas ]]; then
    vistas=0
    shift
fi

cargo build -q -p gd_bridge || fail "bridge build"
# Godot 4.7.2 once segfaulted leaving the editor after a good import, so check the result instead.
godot --headless --path godot --import >/dev/null 2>&1 || true
grep -q '"Bandit"' godot/.godot/global_script_class_cache.cfg || fail "import"

# A fixed frame rate makes the run independent of the machine's speed.
run=(godot --path godot --fixed-fps 60 -s res://tests/playthrough.gd)
if ((vistas)); then
    command -v xvfb-run >/dev/null || fail "xvfb-run not found (or pass --no-vistas)"
    out=${1:-artifacts/vistas/playthrough}
    mkdir -p "$out"
    out=$(cd "$out" && pwd)
    # Stale captures must not stand in for this run's.
    rm -f "$out"/{village_spawn,bridge,surroundings,fight}.png
    export LIBGL_ALWAYS_SOFTWARE=1
    if [[ -f /usr/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
        export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
    fi
    run=(xvfb-run -a -s "-screen 0 1600x900x24" "${run[@]}" --rendering-method gl_compatibility -- "$out")
else
    run+=(--headless)
fi

log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
timeout 300s "${run[@]}" >"$log" 2>&1 || status=$?
sed -n '/^== playthrough summary/,$p' "$log"
# Godot reports a script error and carries on, so an exit code of 0 is not enough.
if ((status != 0)) || grep -q '^SCRIPT ERROR' "$log" || ! grep -q '^RESULT PASS' "$log"; then
    tail -n 20 "$log" >&2
    fail "exit $status"
fi
if ((vistas)); then
    for name in village_spawn bridge surroundings fight; do
        [[ -s "$out/$name.png" ]] || fail "missing vista $name.png"
    done
    echo "vistas in $out"
fi
