#!/usr/bin/env bash
# Build, check and render Aurora Express inside a Bloodshot source checkout.
# Usage: BLOODSHOT_DIR=~/src/bloodshot ./render.sh [stills|render|all]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
: "${BLOODSHOT_DIR:?set BLOODSHOT_DIR to a Bloodshot source checkout (git clone https://github.com/anomalyco/bloodshot)}"
mode="${1:-all}"
out="$here/out"; mkdir -p "$out"

cp "$here/aurora_express.blood" "$BLOODSHOT_DIR/src/examples/flagship/aurora_express.blood"
cd "$BLOODSHOT_DIR"
[ -d .toolchain ] || ./scripts/bloodshot setup
./scripts/bloodshot verify aurora_express            # expect: CLEAN (168 frames, 0 findings)

export BLOODSHOT_DENOISE="${BLOODSHOT_DENOISE:-oidn}"   # Metal only
export BLOODSHOT_SPP="${BLOODSHOT_SPP:-192}"

if [ "$mode" = stills ] || [ "$mode" = all ]; then
  ./target/aurora_express --stills "$out/still" --at f0,f48,f96,f132,f160
fi
if [ "$mode" = render ] || [ "$mode" = all ]; then
  ./scripts/bloodshot render aurora_express "$out/aurora_express.mp4"
  ./scripts/bloodshot qa "$out/aurora_express.mp4" || true
fi
echo "output in $out"
