#!/usr/bin/env python3
"""Convert any video to inky .ivid (1-bit, XOR-delta RLE). Needs ffmpeg + Pillow.
usage: mkvideo.py in.mp4 out.ivid [--w 240] [--h 400] [--fps 8] [--dither bayer|fs] [--max-seconds 60]
Use input "testsrc" to generate a synthetic test clip."""
import argparse, struct, subprocess, sys
from PIL import Image
ap = argparse.ArgumentParser(); ap.add_argument("src"); ap.add_argument("out")
ap.add_argument("--w", type=int, default=240); ap.add_argument("--h", type=int, default=400)
ap.add_argument("--fps", type=int, default=8); ap.add_argument("--dither", default="bayer")
ap.add_argument("--max-seconds", type=float, default=60)
a = ap.parse_args()
src = ["-f", "lavfi", "-i", f"mandelbrot=s={a.w}x{a.h}:rate={a.fps}"] if a.src == "testsrc" else ["-i", a.src]
vf = f"fps={a.fps},scale={a.w}:{a.h}:force_original_aspect_ratio=decrease,pad={a.w}:{a.h}:(ow-iw)/2:(oh-ih)/2:white,format=gray"
cmd = ["ffmpeg", "-loglevel", "error", *src, "-t", str(a.max_seconds), "-vf", vf, "-f", "rawvideo", "-"]
p = subprocess.Popen(cmd, stdout=subprocess.PIPE)
B = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
def to1bit(buf):
    im = Image.frombytes("L", (a.w, a.h), buf)
    if a.dither == "fs":
        return Image.eval(im, lambda v: 255 - v).convert("1").tobytes()  # PIL FS dither; bit set = black after inversion
    px = im.load(); stride = (a.w + 7) // 8; out = bytearray(stride * a.h)
    for y in range(a.h):
        row = B[y & 3]
        for x in range(a.w):
            if px[x, y] < (row[x & 3] + 0.5) * 16: out[y * stride + (x >> 3)] |= 0x80 >> (x & 7)
    return bytes(out)
def varint(n):
    o = bytearray()
    while True:
        b = n & 0x7F; n >>= 7
        o.append(b | (0x80 if n else 0))
        if not n: return o
def delta(prev, cur):
    x = bytes(p ^ c for p, c in zip(prev, cur)); o = bytearray(); i = 0; n = len(x)
    while i < n:
        s = i
        while i < n and x[i] == 0: i += 1
        if i >= n: break
        l = i
        while i < n and (x[i] != 0 or (i + 2 < n and x[i+1] != 0)): i += 1
        o += varint(l - s) + varint(i - l) + x[l:i]
    return bytes(o)
fsz = a.w * a.h; frames = []; prev = bytes(((a.w + 7) // 8) * a.h)
while True:
    buf = p.stdout.read(fsz)
    if len(buf) < fsz: break
    cur = to1bit(buf); d = delta(prev, cur)
    frames.append((1, d) if len(d) < len(cur) else (0, cur)); prev = cur
with open(a.out, "wb") as f:
    f.write(b"IVID" + struct.pack("<HHHHI", 1, a.w, a.h, a.fps, len(frames)))
    for t, d in frames: f.write(struct.pack("<IB", len(d), t) + d)
tot = sum(len(d) for _, d in frames)
print(f"{len(frames)} frames, {tot/1024:.0f} KB ({tot/max(1,len(frames))/1024:.1f} KB/frame avg)")
