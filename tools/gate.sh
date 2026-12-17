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

vista() {
    local dir="$PWD/artifacts/vistas" name png colors
    mkdir -p "$dir" || return 1
    # Invalidate any previous captures before starting Godot.
    rm -f "$dir/village.png" "$dir/bridge.png" "$dir/overlook.png"
    LIBGL_ALWAYS_SOFTWARE=1 timeout 240s xvfb-run -a godot --path godot \
        --rendering-method gl_compatibility -s res://tests/screenshot.gd -- "$dir" || return 1
    for name in village bridge overlook; do
        png="$dir/$name.png"
        [[ -s "$png" ]] || return 1
        colors=$(identify -format '%k' "png:$png") || return 1
        echo "$png ($colors colors)"
        (( colors > 1000 )) || return 1
    done
}

check formatting cargo fmt --all --check
check tests cargo test --workspace
check clippy cargo clippy --workspace --all-targets -- -D warnings
check bridge cargo build -p gd_bridge
check smoke tools/check.sh --smoke-only
check vista vista
