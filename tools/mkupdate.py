#!/usr/bin/env python3
"""Write the update manifest that inky, the web console and the phone app read (docs/UPDATES.md).

usage: mkupdate.py DIR --seq N --build ID --native HASH [--notes TEXT]
DIR holds inky-system-*.zip and inky-app-<variant>.bin files; DIR/manifest.json is written beside them.
"""
import argparse, datetime, glob, hashlib, json, os, re

ap = argparse.ArgumentParser()
ap.add_argument("dir"); ap.add_argument("--seq", type=int, required=True); ap.add_argument("--build", required=True)
ap.add_argument("--native", required=True); ap.add_argument("--notes", default="")
a = ap.parse_args()
vh = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "firmware", "src", "core", "version.h")).read()

def entry(p):
    return {"file": os.path.basename(p), "size": os.path.getsize(p), "sha256": hashlib.sha256(open(p, "rb").read()).hexdigest()}

systems = sorted(glob.glob(os.path.join(a.dir, "inky-system-*.zip")))
if len(systems) != 1: raise SystemExit("mkupdate: expected one inky-system-*.zip in " + a.dir)
fw = {}
for p in sorted(glob.glob(os.path.join(a.dir, "inky-app-*.bin"))):
    fw[re.match(r"inky-app-(.+)\.bin$", os.path.basename(p)).group(1)] = entry(p)
man = {"name": "inky-update", "seq": a.seq, "build": a.build, "native": a.native,
       "version": re.search(r'#define INKY_VERSION "([^"]+)"', vh).group(1), "api": int(re.search(r"#define INKY_API (\d+)", vh).group(1)),
       "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"), "notes": a.notes[:140],
       "system": entry(systems[0]), "firmware": fw}
json.dump(man, open(os.path.join(a.dir, "manifest.json"), "w"), indent=1)
print(json.dumps(man, indent=1))
