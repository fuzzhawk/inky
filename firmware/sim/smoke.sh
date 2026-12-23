#!/usr/bin/env bash
# Build the simulator, run the UI tour against an empty SD card, write screenshots and logs to ./out.
# Fails if any check in the tour fails (expect-running, expect-no-errors) or the simulator crashes.
# With compiled decks in $DECKS (deckc --out), also renders every card of every deck (contact sheets in
# out/decks) and plays the interactive cards with test/play.txt.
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
# over-the-air updates: system packages, trial and rollback, the web console, firmware images
set +e
"$here/test/update.sh" "$here/build/inky_sim" "$out/update" > "$out/update.txt" 2>&1; rc=$?
set -e
grep -E "^(ok|FAIL)|failure" "$out/update.txt" | tail -n 60
if [ $rc -ne 0 ]; then echo "update test FAILED"; exit 1; fi
if [ -n "${DECKS:-}" ]; then
  python3 "$here/../../tools/decktour.py" "$here/build/inky_sim" "$out/decks" $(ls -d "$DECKS"/*/ | grep -v "/test/$")
  cd "$out/decks"
  set +e
  INKY_SD="$out/decks/sd" timeout 900 "$here/build/inky_sim" "$here/test/play.txt" > play.txt 2> play.log
  rc=$?
  set -e
  grep -E "^(ok|FAIL)" play.txt
  if [ $rc -ne 0 ]; then echo "deck play test FAILED (exit $rc)"; tail -n 40 play.log; exit 1; fi
  # on-device deck download from a local copy of the feed
  (cd "$DECKS" && exec python3 -m http.server 18093 >/dev/null 2>&1) & srv=$!
  sleep 1; rm -rf "$out/sync" && mkdir -p "$out/sync/sd" && cd "$out/sync"
  set +e
  INKY_SD="$out/sync/sd" INKY_HTTP_PORT=18094 timeout 600 "$here/build/inky_sim" "$here/test/sync.txt" > sync.txt 2> sync.log
  rc=$?
  set -e
  kill $srv 2>/dev/null || true
  grep -E "^(ok|FAIL)" sync.txt
  if [ $rc -ne 0 ]; then echo "deck download test FAILED (exit $rc)"; tail -n 40 sync.log; exit 1; fi
fi
echo "screenshots in $out"
