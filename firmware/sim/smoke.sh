#!/usr/bin/env bash
# Build the simulator, run the UI tour against an empty SD card, write screenshots and logs to ./out.
# Fails if any check in the tour fails (expect-running, expect-no-errors) or the simulator crashes.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; out="${1:-$here/out}"
cmake -S "$here" -B "$here/build" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null && cmake --build "$here/build" -j >/dev/null
rm -rf "$out" && mkdir -p "$out/sd"
cd "$out"
set +e
INKY_SD="$out/sd" INKY_HTTP_PORT=18080 timeout 600 "$here/build/inky_sim" "$here/test/tour.txt" > tour.txt 2> sim.log
rc=$?
set -e
tail -n 40 tour.txt
if [ $rc -ne 0 ]; then echo "simulator tour FAILED (exit $rc); see sim.log"; tail -n 60 sim.log; exit 1; fi
# errors other than the deliberate ones in the Fault injection group fail the run
if grep -E "\] E " sim.log | grep -vE "card faults\.[0-9]" ; then echo "unexpected errors in sim.log"; exit 1; fi
echo "screenshots in $out"
