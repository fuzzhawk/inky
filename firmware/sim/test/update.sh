#!/usr/bin/env bash
# Over-the-air updates in the simulator: system packages (install, trial, automatic rollback, refusal of bad
# packages, overrides), the web console and /rescue, Lua routes, gfx.save, and firmware images (refused, accepted,
# trial, confirm, rollback). usage: update.sh SIM_BINARY OUT_DIR
set -uo pipefail
sim="$1"; out="$2"; here="$(cd "$(dirname "$0")" && pwd)"; root="$here/../../.."
port=18121; fails=0
rm -rf "$out" && mkdir -p "$out/sd/inky" && cd "$out"
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got: $2, wanted: $3)"; fi; }
contains() { if printf '%s' "$2" | grep -q -- "$3"; then ok "$1"; else bad "$1 (got: $(printf '%s' "$2" | head -c 300))"; fi; }
start() {   # start the simulator with a script; wait for its pairing code
  (INKY_SD="$out/sd" INKY_HTTP_PORT=$port timeout 600 "$sim" "$here/$1" > "$1.out" 2> "$1.log"; echo $? > "$1.rc") &
  for i in $(seq 1 100); do grep -q "PAIRCODE" "$1.log" 2>/dev/null && break; sleep 0.1; done
  code=$(grep -o "PAIRCODE [0-9]*" "$1.log" | tail -1 | cut -d' ' -f2)
  TOK=$(curl -s -X POST --data "$code" localhost:$port/api/pair | python3 -c "import json,sys; print(json.load(sys.stdin).get('token',''))")
  [ -n "$TOK" ] || { echo "FAIL could not pair"; exit 1; }
}
H() { curl -s -H "x-inky-token: $TOK" "$@"; }
st() { H localhost:$port/api/update | python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }
lua() { H -X POST --data "$1" localhost:$port/api/eval | tr -d '\n'; }
waitfor() { for i in $(seq 1 150); do [ -e "$out/sd/inky/$1" ] && return 0; sleep 0.2; done; bad "timed out waiting for $1"; }

# packages: A (r5, with a marker file), B (r6, boot.lua broken), old (r0), and a corrupted copy of A
mkdir -p ovA/sys/data ovB/sys
echo -n "package A" > ovA/sys/data/pkgmark.txt
cp ovA/sys/data/pkgmark.txt ovB/pkgmark.txt
printf 'this is not lua (\n' > ovB/sys/boot.lua
python3 "$root/tools/mksyspkg.py" "$root/firmware/lua" A.zip --seq 5 --build pkgA --override ovA >/dev/null
python3 "$root/tools/mksyspkg.py" "$root/firmware/lua" B.zip --seq 6 --build pkgB --override ovA --override ovB >/dev/null
python3 "$root/tools/mksyspkg.py" "$root/firmware/lua" old.zip --seq 0 --build old >/dev/null
python3 - <<'PY'
import zipfile
src = zipfile.ZipFile("A.zip"); dst = zipfile.ZipFile("bad.zip", "w", zipfile.ZIP_DEFLATED)
for i in src.infolist():
    d = src.read(i.filename)
    if i.filename == "sys/home.lua": d = d.replace(b"local", b"LOCAL", 1)   # checksum no longer matches the manifest
    dst.writestr(i.filename, d)
dst.close()
PY

start update1.txt
check "factory system at first" "$(st "d['system']['source']")" "factory"
contains "web console served" "$(curl -s localhost:$port/)" "inky console"
contains "rescue page served" "$(curl -s localhost:$port/rescue)" "inky rescue"
check "API needs pairing" "$(curl -s -o /dev/null -w '%{http_code}' localhost:$port/api/update)" "401"
contains "old package refused" "$(H -X POST --data-binary @old.zip localhost:$port/api/update/system)" "not newer"
contains "damaged package refused" "$(H -X POST --data-binary @bad.zip localhost:$port/api/update/system)" "damaged"
contains "upload checksum checked" "$(H -X POST --data-binary @A.zip "localhost:$port/api/update/system?sha256=00ff")" "checksum mismatch"
contains "package A installs" "$(H -X POST --data-binary @A.zip localhost:$port/api/update/system)" '"ok":true'
sleep 1.5
check "package A runs" "$(lua 'return fs.read("sys/data/pkgmark.txt")')" "package A"
check "package A on trial" "$(st "d['trial'] and d['system']['id']")" "s5-pkgA"
contains "console served from the package" "$(curl -s -o /dev/null -w '%{http_code}' localhost:$port/console.js)" "200"
# single-file overrides win over the package, and can be moved aside
H -X PUT --data "override" "localhost:$port/api/file?path=sys/data/pkgmark.txt" >/dev/null
check "override wins" "$(lua 'return fs.read("sys/data/pkgmark.txt")')" "override"
check "override counted" "$(st "d['overrides']")" "1"
contains "overrides moved aside" "$(H -X POST localhost:$port/api/update/overrides)" '"moved":1'
sleep 1.5
check "package file back" "$(lua 'return fs.read("sys/data/pkgmark.txt")')" "package A"
# the trial is confirmed after a healthy minute
touch "$out/sd/inky/phase-wait"; waitfor phase-waited
check "package A confirmed" "$(st "d['trial']")" "False"
# B can't start: inky goes back to A by itself
contains "package B installs" "$(H -X POST --data-binary @B.zip localhost:$port/api/update/system)" '"ok":true'
sleep 2.5
check "broken B rolled back to A" "$(st "d['system']['id']")" "s5-pkgA"
contains "rollback noted" "$(st "d['note']")" "went back"
check "scripts still running" "$(lua 'return require("app").top().name')" "home"
# rollback to the firmware's own system and back to A
H -X POST "localhost:$port/api/update/rollback?what=factory" >/dev/null; sleep 1.5
check "factory system on request" "$(st "d['system']['source']")" "factory"
contains "A installs again" "$(H -X POST --data-binary @A.zip localhost:$port/api/update/system)" '"ok":true'
sleep 1.5
# general tools: Lua routes, gfx.save, fs.sha256, fs.unzip
lua 'require("routes").add("GET", "/x/hello/(%w+)", function(req, who) return "hi " .. who .. (req.params.x or "") end) return 1' >/dev/null
check "Lua route" "$(H "localhost:$port/x/hello/bob?x=!")" "hi bob!"
check "Lua route JSON" "$(H localhost:$port/x/shell | python3 -c 'import json,sys; print(json.load(sys.stdin)["stack"][0])')" "home"
check "unknown Lua route" "$(H -o /dev/null -w '%{http_code}' localhost:$port/x/nothing)" "404"
check "gfx.save 1-bit screen" "$(lua 'gfx.save("t.ib", 1) return fs.size("t.ib")')" "48012"
check "gfx.save 2-bit area" "$(lua 'gfx.save("t2.ib", 2, 0, 0, 100, 10) return fs.size("t2.ib")')" "262"
check "fs.sha256" "$(lua 'fs.write("h.txt", "abc") return fs.sha256("h.txt")')" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
cp A.zip sd/inky/A.zip
check "fs.unzip" "$(lua 'return fs.unzip("A.zip", "unz") > 50 and fs.read("unz/sys/data/pkgmark.txt")')" "package A"
# firmware images
head -c 200000 /dev/urandom > junk.bin
contains "random data refused" "$(H -X POST --data-binary @junk.bin localhost:$port/api/update/firmware)" "not an ESP32"
python3 - <<'PY'
import os
app = bytearray(b"\xe9" + os.urandom(150000)); m = b"INKY-FW1;variant=other;api=3;"; app[90000:90000 + len(m)] = m
open("wrongboard.bin", "wb").write(app)
app = bytearray(b"\xe9" + os.urandom(150000)); app[5000:5010] = b"\x00" * 10
open("nomarker.bin", "wb").write(app)
app = bytearray(b"\xe9" + os.urandom(150000)); m = b"INKY-FW1;variant=sim;api=3;"; app[70000:70000 + len(m)] = m
merged = bytearray(b"\xe9" + bytes(0x10000 - 1)); merged[0x8000:0x8002] = b"\xaa\x50"
open("merged.bin", "wb").write(bytes(merged) + bytes(app))
PY
contains "foreign firmware refused" "$(H -X POST --data-binary @nomarker.bin localhost:$port/api/update/firmware)" "inky marker"
contains "other board refused" "$(H -X POST --data-binary @wrongboard.bin localhost:$port/api/update/firmware)" "for the"
contains "merged inky image accepted" "$(H -X POST --data-binary @merged.bin localhost:$port/api/update/firmware)" '"restart":true'
for i in $(seq 1 50); do [ -e update1.txt.rc ] && break; sleep 0.2; done
check "restarts into it" "$(cat update1.txt.rc 2>/dev/null)" "3"
check "app part only was written" "$(stat -c %s sim-ota/app1.bin 2>/dev/null)" "150001"

start update2.txt
for i in $(seq 1 600); do grep -q "expect-no-errors" update2.txt.out 2>/dev/null && break; grep -qE "^(ok|FAIL)" update2.txt.out 2>/dev/null; [ -e update2.txt.rc ] && break; sleep 0.2; [ "$(grep -c '^ok\|^FAIL' update2.txt.out 2>/dev/null)" -ge 4 ] && break; done
touch "$out/sd/inky/test-done"
for i in $(seq 1 50); do [ -e update2.txt.rc ] && break; sleep 0.2; done
grep -E "^(ok|FAIL)" update2.txt.out | sed 's/^/     /'
check "trial run finished" "$(cat update2.txt.rc 2>/dev/null)" "0"
# sys.flash, then a new firmware that never runs a healthy minute: after 3 starts the previous one comes back
cp merged.bin sd/inky/fw.bin
INKY_SD="$out/sd" timeout 120 "$sim" "$here/update3.txt" > update3.out 2> update3.log; rc=$?
check "sys.flash installs and restarts" "$rc" "3"
for n in 1 2 3 4; do INKY_SD="$out/sd" timeout 60 "$sim" "$here/update4.txt" > update4-$n.out 2> update4-$n.log; done
contains "start 3 still on trial" "$(cat update4-3.out)" "trial 3 on app0"
contains "start 4 back on the old firmware" "$(cat update4-4.out)" "trial -1 on app1"
contains "and says so" "$(cat update4-4.log)" "went back to the previous firmware"
# inky updates itself from a manifest on a web server (Settings > Software update)
mkdir -p srv && python3 "$root/tools/mksyspkg.py" "$root/firmware/lua" srv/inky-system-r7.zip --seq 7 --build srv >/dev/null
cp merged.bin srv/inky-app-sim.bin
python3 "$root/tools/mkupdate.py" srv --seq 7 --build srv --native local --notes "test" >/dev/null
(cd srv && exec python3 -m http.server 18122 >/dev/null 2>&1) & srv=$!
sleep 1
INKY_SD="$out/sd" timeout 200 "$sim" "$here/update5.txt" > update5.out 2> update5.log; rc=$?
kill $srv 2>/dev/null
grep -E "^(ok|FAIL)" update5.out | sed 's/^/     /'
check "self-update run" "$rc" "0"
echo "$fails failure(s)"
[ $fails -eq 0 ]
