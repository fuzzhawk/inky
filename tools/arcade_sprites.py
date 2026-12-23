#!/usr/bin/env python3
"""Bake Arcade sprites from the Crystal Sprite engine (F33d repo, www/js/crystal/engine.js).

usage: arcade_sprites.py ENGINE.js OUTDIR

Writes OUTDIR/<name>_<anim>_<dir>.ib: 8-bit grey strips, frames side by side at SCALE x the engine's 40x40.
Pixel 255 means transparent (draw with key=255); the sprite's own whites are kept at 250 or below.
Side-view strips are baked facing east only; the game mirrors them for west (core.lua K.sprite).
"""
import json, os, struct, subprocess, sys

SCALE = 1
CHARS = {
    # Ink Ronin
    "ronin":   ({"job": "Monk", "hair": "topknot", "hairColor": "Ink", "head": "none", "top": "robe", "topColor": "Linen",
                 "bot": "pants", "botColor": "Coal", "weapon": "sword", "cape": "none", "beard": "stubble"},
                ["idle", "run", "attack", "flinch", "knockdown", "kneel", "cheer"], ["E"]),
    "ninja":   ({"job": "Thief", "head": "hood", "headColor": "Coal", "top": "longsleeve", "topColor": "Coal", "bot": "pants",
                 "botColor": "Coal", "weapon": "dagger"}, ["idle", "attack", "knockdown", "cast"], ["E"]),
    "archer":  ({"job": "Ranger", "head": "hood", "headColor": "Forest", "weapon": "staff"}, ["idle", "shoot", "knockdown"], ["E"]),
    "shield":  ({"job": "Knight", "cape": "none"}, ["idle", "attack", "flinch", "knockdown"], ["E"]),
    "oni":     ({"job": "Knight", "head": "helm", "headColor": "Coal", "top": "armor", "topColor": "Coal", "cape": "cape",
                 "capeColor": "Scarlet", "weapon": "saber"}, ["idle", "attack", "flinch", "knockdown"], ["E"]),
    # Plague Lantern: OSSUARY's plague doctor
    "doctor":  ({"job": "Detective", "head": "fedora", "headColor": "Coal", "top": "coat", "topColor": "Coal", "cape": "cape",
                 "capeColor": "Coal", "hands": "gloves", "handsColor": "Coal", "weapon": "staff", "beard": "none"},
                ["idle", "walk", "cast", "flinch"], ["S", "N", "E"]),
    # Rooftop Courier
    "courier": ({"job": "Punk", "hair": "mohawk", "top": "jacket", "weapon": "none"}, ["run", "jump", "land", "kneel", "idle", "flinch", "cheer"], ["E"]),
    # Ziggurat: the descending queen; One Room Deep: the wanderer; Cave Diver: the miner
    "queen":   ({"job": "White Mage", "hair": "long", "hairColor": "Ink", "head": "wizard", "top": "robe", "weapon": "staff"},
                ["idle", "walk", "kneel", "cast"], ["S", "N", "E"]),
    "hero":    ({"job": "Freelancer", "weapon": "none", "cape": "cape", "capeColor": "Coal"}, ["idle", "walk", "attack", "cheer"], ["S", "N", "E"]),
    "miner":   ({"job": "Construction Worker", "weapon": "wrench"}, ["idle", "walk", "attack", "cheer"], ["S", "N", "E"]),
}

JS = r"""
const F = require(process.argv[1]);
const spec = JSON.parse(process.argv[2]);
const out = {};
for (const [name, [ch, anims, dirs]] of Object.entries(spec)) {
  F.setCharacter(ch, 3);
  out[name] = {};
  for (const a of anims) for (const d of dirs) {
    const n = F.animations[a].frames, fr = [];
    for (let k = 0; k < n; k++) fr.push(Buffer.from(F.frame(d, a, k).data || F.frame(d, a, k)).toString('base64'));
    out[name][a + '_' + d] = fr;
  }
}
process.stdout.write(JSON.stringify(out));
"""

def tone(r, g, b, a):
    if a < 128: return 255
    y = 0.3 * r + 0.59 * g + 0.11 * b
    # push toward ink: darks to black, lights to paper, midtones stay grey for the panel's dither
    # posterize for the panel: ink, one mid grey (dithered on screen), paper
    if y < 80: return 0
    if y < 165: return 120
    return 250

def main():
    eng, outdir = os.path.abspath(sys.argv[1]), sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    import base64
    raw = subprocess.run(["node", "-e", JS, eng, json.dumps(CHARS)], capture_output=True, check=True).stdout
    data = json.loads(raw)
    total = 0
    for name, strips in data.items():
        for key, frames in strips.items():
            n = len(frames); fw = 40 * SCALE; W = fw * n; H = 40 * SCALE
            px = bytearray([255]) * (W * H)
            for k, b64 in enumerate(frames):
                rgba = base64.b64decode(b64)
                for y in range(40):
                    for x in range(40):
                        i = (y * 40 + x) * 4
                        v = tone(rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3])
                        if v == 255: continue
                        for sy in range(SCALE):
                            row = (y * SCALE + sy) * W + k * fw + x * SCALE
                            for sx in range(SCALE): px[row + sx] = v
            blob = b"IMG1" + struct.pack("<HHBBH", W, H, 8, 0, 0) + bytes(px)
            with open(os.path.join(outdir, f"{name}_{key}.ib"), "wb") as f: f.write(blob)
            total += len(blob)
    print(f"sprites: {sum(len(s) for s in data.values())} strips, {total // 1024} KB")

if __name__ == "__main__":
    main()
