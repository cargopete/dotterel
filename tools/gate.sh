#!/usr/bin/env bash
# Linux prerequisites: Rust, Godot 4.7.x, Xvfb, xauth, Mesa and ImageMagick.
set -euo pipefail
cd "$(dirname "$0")/.."
export XDG_DATA_HOME="$PWD/.godot-user"
export XDG_CACHE_HOME="$XDG_DATA_HOME/cache"
export XDG_CONFIG_HOME="$XDG_DATA_HOME/config"
# Select Mesa explicitly so Xvfb does not probe hardware EGL drivers.
if [[ -f /usr/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
    export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
fi

check() {
    local name=$1
    shift
    if "$@"; then
        echo "PASS $name"
    else
        echo "FAIL $name" >&2
        exit 1
    fi
}

# Every PNG below must be non-empty with more than one colour. xvfb gets a 1600x900 screen so the
# window is not clamped.
# At 30 simulated fps the eight attack frames land mid-swing even on slow llvmpipe runners.
capture() {
    local out=$1 timeout=$2 script=$3
    shift 3
    LIBGL_ALWAYS_SOFTWARE=1 timeout "$timeout" xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot \
        --rendering-method gl_compatibility --resolution 1600x900 --fixed-fps 30 -s "$script" -- "$out" "$@" || return 1
}

verify_png() {
    local png=$1 colors
    [[ -s "$png" ]] || { echo "missing $png" >&2; return 1; }
    colors=$(identify -format '%k' "png:$png") || return 1
    echo "$png ($colors colors)"
    (( colors > 1 ))
}

vista() {
    local dir="$PWD/artifacts/vistas" png
    mkdir -p "$dir" || return 1
    # Invalidate any previous captures before starting Godot.
    rm -f "$dir"/*.png || return 1
    capture "$dir/main.png" 180s res://tests/screenshot.gd || return 1
    verify_png "$dir/main.png" || return 1
    capture "$dir" 300s res://tests/vistas.gd || return 1
    for png in village_square stone_bridge overlook; do
        verify_png "$dir/$png.png" || return 1
    done
}

check formatting cargo fmt --all --check
check tests cargo test --workspace
check clippy cargo clippy --workspace --all-targets -- -D warnings
check bridge cargo build -p gd_bridge
check smoke tools/check.sh --smoke-only
# The playthrough removes old stills before it runs, so these are from this run.
stills() {
    local take
    for take in avoid fight defeat; do
        verify_png "artifacts/vistas/playthrough_$take.png" || return 1
    done
}

# Stage 2 from looting to morning. A script error does not fail Godot's exit code, so look for it.
survival() {
    local log status=0
    log=$(mktemp) || return 1
    timeout 180s godot --headless --path godot --fixed-fps 60 -s res://tests/survival.gd >"$log" 2>&1 || status=$?
    grep -E '^(ok|FAIL|SCRIPT ERROR)|failure' "$log"
    if grep -q '^SCRIPT ERROR' "$log"; then status=1; fi
    rm -f "$log"
    return "$status"
}

# The first quest, both ways, with a defeat and a fresh game loaded at every stage.
quest() {
    local log status=0
    log=$(mktemp) || return 1
    timeout -k 10s 300s godot --headless --audio-driver Dummy --path godot --fixed-fps 60 \
        -s res://tests/quest_playthrough.gd >"$log" 2>&1 || status=$?
    grep -E '^(ok|FAIL|SCRIPT ERROR)|failure' "$log"
    if grep -q '^SCRIPT ERROR' "$log"; then status=1; fi
    rm -f "$log"
    return "$status"
}

check survival survival
check quest quest
check vista vista
check playthrough tools/playthrough.sh artifacts/vistas
check stills stills
