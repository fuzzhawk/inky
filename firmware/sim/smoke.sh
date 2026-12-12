#!/usr/bin/env bash
# Build the simulator, make an SD card of fixtures, run the UI tour, write screenshots to ./out
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; out="${1:-$here/out}"
cmake -S "$here" -B "$here/build" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null && cmake --build "$here/build" -j >/dev/null
rm -rf "$out" && mkdir -p "$out/sd"
python3 "$here/../../tools/make_fixtures.py" "$out/sd" ${EPUB:-}
cd "$out" && INKY_SD="$out/sd" "$here/build/inky_sim" "$here/test/tour.txt" 2>sim.log
echo "screenshots in $out"
