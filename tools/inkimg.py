#!/usr/bin/env python3
"""Convert pictures to inky's .ib format.

usage: inkimg.py IN [OUT.ib] [--w 480] [--h 800] [--gray] [--bpp 1|2|8] [--fit contain|cover] [--contrast 1.2]

.ib layout: "IMG1" u16 width, u16 height, u8 bpp, u8 flags, u16 reserved, then rows padded to whole bytes.
  bpp 1: bit set = black (MSB first). bpp 2: 0 black, 1 dark, 2 light, 3 white. bpp 8: 0 black .. 255 white.
1-bit images are Floyd-Steinberg dithered (good for engravings and line art); --gray makes 2-bit images that the
device shows with its 4-level gray refresh. The X4 Pro's gray levels are uneven (about 0, 17 %, 49 %, 100 %), so
2-bit output is mapped to those measured levels before dithering.
"""
import argparse, struct, sys
from PIL import Image, ImageOps, ImageEnhance

SHOWN = [0, 43, 125, 255]   # what the panel actually shows for gray levels 0..3 (measured)


def fit_image(im, w, h, mode="contain", crop=None, focus=None):
    im = ImageOps.exif_transpose(im).convert("L")
    if crop:   # fractions of the source: left, top, right, bottom
        W, H = im.size
        im = im.crop((round(crop[0] * W), round(crop[1] * H), round(crop[2] * W), round(crop[3] * H)))
    if mode == "cover":
        return ImageOps.fit(im, (w, h), Image.LANCZOS, centering=tuple(focus) if focus else (0.5, 0.5))
    im.thumbnail((w, h), Image.LANCZOS)
    return im


def dither_levels(im, levels):
    """Floyd-Steinberg to the given output levels (list of 0..255); returns list of level indices per pixel."""
    w, h = im.size
    px = [float(v) for v in im.getdata()]
    out = bytearray(w * h)
    for y in range(h):
        row = y * w
        for x in range(w):
            i = row + x
            v = px[i]
            k = min(range(len(levels)), key=lambda j: abs(levels[j] - v))
            out[i] = k
            e = v - levels[k]
            if e:
                if x + 1 < w: px[i + 1] += e * 7 / 16
                if y + 1 < h:
                    if x > 0: px[i + w - 1] += e * 3 / 16
                    px[i + w] += e * 5 / 16
                    if x + 1 < w: px[i + w + 1] += e * 1 / 16
    return out


def encode(im, bpp=1):
    w, h = im.size
    if bpp == 8:
        data = bytes(im.getdata())
    elif bpp == 1:
        bw = im.convert("1")   # PIL's Floyd-Steinberg; 0 = black
        stride = (w + 7) // 8
        src = bw.tobytes()      # 1-bit packed, 1 = white
        data = bytes((~b) & 0xFF for b in src)
        assert len(data) == stride * h
    else:
        idx = dither_levels(im, SHOWN)
        stride = (w + 3) // 4
        buf = bytearray(stride * h)
        for y in range(h):
            for x in range(w):
                buf[y * stride + x // 4] |= idx[y * w + x] << (6 - 2 * (x % 4))
        data = bytes(buf)
    return b"IMG1" + struct.pack("<HHBBH", w, h, bpp, 0, 0) + data


def convert(src, dst, w=480, h=800, bpp=1, fit="contain", contrast=1.0, crop=None, focus=None, levels=None, gamma=None):
    im = Image.open(src)
    if im.mode in ("RGBA", "LA", "P"):
        im = im.convert("RGBA"); bg = Image.new("RGBA", im.size, (255, 255, 255, 255)); im = Image.alpha_composite(bg, im)
    im = fit_image(im, w, h, fit, crop, focus)
    if levels:      # stretch tones so the darkest/lightest `levels` % become black/white
        from PIL import ImageOps
        im = ImageOps.autocontrast(im.convert("RGB"), cutoff=levels)
    if gamma and gamma != 1.0:      # below 1 lightens the mid-tones (dark paintings dither to mud otherwise)
        lut = [round(255 * (i / 255) ** gamma) for i in range(256)]
        im = im.convert("RGB").point(lut * 3)
    if contrast != 1.0:
        im = ImageEnhance.Contrast(im).enhance(contrast)
    blob = encode(im, bpp)
    with open(dst, "wb") as f:
        f.write(blob)
    return im.size, len(blob)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst", nargs="?")
    ap.add_argument("--w", type=int, default=480); ap.add_argument("--h", type=int, default=800)
    ap.add_argument("--gray", action="store_true"); ap.add_argument("--bpp", type=int)
    ap.add_argument("--fit", default="contain"); ap.add_argument("--contrast", type=float, default=1.0)
    a = ap.parse_args()
    bpp = a.bpp or (2 if a.gray else 1)
    dst = a.dst or a.src.rsplit(".", 1)[0] + ".ib"
    size, n = convert(a.src, dst, a.w, a.h, bpp, a.fit, a.contrast)
    print(f"{dst}: {size[0]}x{size[1]} {bpp}-bit, {n // 1024} KB")
