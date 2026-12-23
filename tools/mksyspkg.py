#!/usr/bin/env python3
"""Build an inky system package: the Lua system (sys/: shell, cards, fonts, data) and the web console (web/), as one
zip that inky installs over Wi-Fi without a firmware flash (firmware/src/core/update.h, docs/UPDATES.md).

usage: mksyspkg.py SRC_DIR OUT.zip [--seq N] [--build ID] [--override DIR ...]
  SRC_DIR     firmware/lua (only its sys/ and web/ go in)
  --seq       orders packages; a package installs only if its seq is newer than the firmware's own system
              (default: $INKY_SEQ, else 0)
  --build     a label shown on the device (default: $INKY_BUILD, else "local")
  --override  extra folders laid over SRC_DIR (same layout), e.g. a test that swaps one file
manifest.json: {name: "inky-system", version, build, seq, api, created, files: {path: sha256}}
"""
import argparse, datetime, hashlib, json, os, re, sys, zipfile

ap = argparse.ArgumentParser()
ap.add_argument("src"); ap.add_argument("out")
ap.add_argument("--seq", type=int, default=int(os.environ.get("INKY_SEQ", "0") or 0))
ap.add_argument("--build", default=os.environ.get("INKY_BUILD", "") or "local")
ap.add_argument("--override", action="append", default=[])
a = ap.parse_args()

here = os.path.dirname(os.path.abspath(__file__))
vh = open(os.path.join(here, "..", "firmware", "src", "core", "version.h")).read()
version = re.search(r'#define INKY_VERSION "([^"]+)"', vh).group(1)
api = int(re.search(r"#define INKY_API (\d+)", vh).group(1))

files = {}
for root_dir in [a.src] + a.override:
    for top in ("sys", "web"):
        base = os.path.join(root_dir, top)
        for root, dirs, names in os.walk(base):
            dirs.sort()
            for n in sorted(names):
                if n.startswith(".") or n.endswith((".md", ".py")):
                    continue
                p = os.path.join(root, n)
                files[os.path.relpath(p, root_dir).replace(os.sep, "/")] = p
if "sys/boot.lua" not in files:
    sys.exit("mksyspkg: no sys/boot.lua under " + a.src)
sums = {rel: hashlib.sha256(open(p, "rb").read()).hexdigest() for rel, p in sorted(files.items())}
manifest = {"name": "inky-system", "version": version, "build": a.build, "seq": a.seq, "api": api,
            "created": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "files": sums}
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
with zipfile.ZipFile(a.out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    z.writestr("manifest.json", json.dumps(manifest, indent=1))
    for rel, p in sorted(files.items()):
        z.write(p, rel)
print(f"system package {version} r{a.seq} ({a.build}): {len(files)} files, {os.path.getsize(a.out) // 1024} KB -> {a.out}")
