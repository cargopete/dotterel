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

# The two takes again, this time drawn, with a PNG per beat for review.
playthrough() {
    local dir="$PWD/artifacts/vistas" beat png colors
    mkdir -p "$dir" || return 1
    rm -f "$dir"/scripted_*.png || return 1
    LIBGL_ALWAYS_SOFTWARE=1 timeout 300s xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot \
        --rendering-method gl_compatibility --resolution 1600x900 --fixed-fps 60 \
        -s res://tests/playthrough.gd -- "$dir" || return 1
    for beat in pass_jump pass_end fight_jump fight_swing fight_end; do
        png="$dir/scripted_$beat.png"
        [[ -s "$png" ]] || return 1
        colors=$(identify -format '%k' "png:$png") || return 1
        echo "$png ($colors colors)"
        (( colors > 1 )) || return 1
    done
}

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

vista() {
    local png="$PWD/artifacts/vistas/main.png" colors
    mkdir -p "$(dirname "$png")" || return 1
    # Invalidate any previous capture before starting Godot.
    : > "$png" || return 1
    LIBGL_ALWAYS_SOFTWARE=1 timeout 120s xvfb-run -a godot --path godot \
        --rendering-method gl_compatibility -s res://tests/screenshot.gd -- "$png" || return 1
    [[ -s "$png" ]] || return 1
    colors=$(identify -format '%k' "png:$png") || return 1
    echo "$png ($colors colors)"
    (( colors > 1 ))
}

check formatting cargo fmt --all --check
check tests cargo test --workspace
check clippy cargo clippy --workspace --all-targets -- -D warnings
check bridge cargo build -p gd_bridge
check smoke tools/check.sh --smoke-only
check vista vista
check playthrough playthrough
