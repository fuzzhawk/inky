#!/usr/bin/env python3
"""Rasterise TTF fonts into inky's 1-bit runtime font format (.ifnt).

usage: mkfont.py fonts.json OUTDIR      (builds every font in the list)
       mkfont.py FILE.ttf PX OUT.ifnt [charset]

.ifnt layout (little endian):
  "IFN1" u8 ascent u8 descent u8 lineH u8 flags u16 count u16 reserved
  count x { u32 cp, u32 off, u8 w, u8 h, i8 dx, i8 dy, u8 adv, u8[3] pad }   (16 bytes, sorted by cp)
  bitmap bytes: per glyph h rows of ceil(w/8) bytes, MSB first, bit set = ink
"""
import json, os, struct, sys
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
LATIN = list(range(32, 127)) + list(range(160, 256)) + [
    *range(0x100, 0x180), *range(0x391, 0x3AA), *range(0x3B1, 0x3CA), 0x192, 0x2BB, 0x2BC, 0x2BE, 0x2BF, 0x2C6, 0x2DC, 0x2032, 0x2033, 0x2212,
    0x2013, 0x2014, 0x2018, 0x2019, 0x201A, 0x201C, 0x201D, 0x201E, 0x2020, 0x2021, 0x2022, 0x2026, 0x2030,
    0x2039, 0x203A, 0x20AC, 0x2122, 0x2190, 0x2191, 0x2192, 0x2193, 0x25B6, 0x25C0, 0x2605, 0x2606, 0x2016,
    # dot-below and dot-above letters for transliterated Sanskrit, Arabic and Persian names (ḍ ḥ ḷ ṁ ṃ ṅ ṇ ṛ ṝ ṣ ṭ ẓ)
    0x1E0C, 0x1E0D, 0x1E24, 0x1E25, 0x1E36, 0x1E37, 0x1E40, 0x1E41, 0x1E42, 0x1E43, 0x1E44, 0x1E45, 0x1E46, 0x1E47,
    0x1E5A, 0x1E5B, 0x1E5C, 0x1E5D, 0x1E62, 0x1E63, 0x1E6C, 0x1E6D, 0x1E92, 0x1E93]
SYMBOLS = (list(range(0x2609, 0x260A)) + [0x263D, 0x263E, 0x263F, 0x2640, 0x2642, 0x2643, 0x2644, 0x2645, 0x2646, 0x2647]
           + list(range(0x2648, 0x2654)) + list(range(0x2654, 0x2660)) + list(range(0x2660, 0x2668))
           + list(range(0x2680, 0x2686)) + list(range(0x2630, 0x2638)) + list(range(0x4DC0, 0x4E00))
           + [0x262F, 0x2625, 0x2626, 0x2627, 0x2629, 0x262C, 0x2638, 0x263C, 0x2604, 0x2600, 0x2601, 0x2602, 0x2603,
              0x2720, 0x2721, 0x260D, 0x2726, 0x2727, 0x2735, 0x2042, 0x2234, 0x2235, 0x221E, 0x2206, 0x2207, 0x25B3, 0x25BD, 0x25CB,
              0x25CF, 0x25A0, 0x25A1, 0x25C6, 0x25C7, 0x2316, 0x2318, 0x2042, 0x26A2, 0x26A3, 0x26A4, 0x26B2, 0x2690,
              0x2691, 0x269B, 0x26B9, 0x26CE, 0x2694, 0x2696, 0x2697, 0x2698, 0x2699, 0x26A1, 0x2639, 0x263A, 0x2620,
              0x2622, 0x2623, 0x2618, 0x2740, 0x2766, 0x2767, 0x2619, 0x2042, 0x00A7, 0x00B6, 0x2022, 0x25E6, 0x2219,
              0x2190, 0x2191, 0x2192, 0x2193, 0x21BA, 0x21BB, 0x2713, 0x2717, 0x2610, 0x2611, 0x2612, 0x2301, 0x2307, 0x224B, 0x2248])
CHARSETS = {"latin": LATIN, "symbols": sorted(set(SYMBOLS + list(range(32, 127))))}


def build(ttf, px, out, charset="latin", threshold=110):
    if not os.path.isabs(ttf):
        cands = [os.path.join(HERE, "fonts", ttf), "/usr/share/fonts/truetype/dejavu/" + ttf]
        ttf = next((c for c in cands if os.path.exists(c)), cands[0])
    f = ImageFont.truetype(ttf, px)
    asc, desc = f.getmetrics()
    glyphs, bits = [], bytearray()
    # what this font draws for a character it lacks (.notdef): a box, or nothing
    nd = f.getmask(chr(0x10FFFD)); notdef = (nd.size, bytes(nd), f.getbbox(chr(0x10FFFD)))
    for cp in sorted(set(CHARSETS[charset])):
        ch = chr(cp)
        # skip characters the font does not have, so the device falls back to the symbols font
        if cp > 32 and cp not in (0xA0,):
            m = f.getmask(ch)
            if not m.getbbox() or (m.size, bytes(m), f.getbbox(ch)) == notdef:
                continue
        adv = round(f.getlength(ch))
        l, t, r, b = f.getbbox(ch)
        w, h = max(0, r - l), max(0, b - t)
        off = len(bits)
        if w and h:
            im = Image.new("L", (w, h), 0)
            ImageDraw.Draw(im).text((-l, -t), ch, font=f, fill=255)
            px_ = im.load()
            rowb = (w + 7) // 8
            for y in range(h):
                for xb in range(rowb):
                    v = 0
                    for k in range(8):
                        x = xb * 8 + k
                        if x < w and px_[x, y] > threshold:
                            v |= 0x80 >> k
                    bits.append(v)
        glyphs.append((cp, off, min(w, 255), min(h, 255), max(-128, min(127, l)), max(-128, min(127, t - asc)), min(adv, 255)))
    lineh = asc + desc + max(2, px // 6)
    data = b"IFN1" + struct.pack("<BBBBHH", min(asc, 255), min(desc, 255), min(lineh, 255), 0, len(glyphs), 0)
    for g in glyphs:
        data += struct.pack("<IIBBbbB3x", *g)
    data += bytes(bits)
    with open(out, "wb") as fh:
        fh.write(data)
    return len(glyphs), len(data)


if __name__ == "__main__":
    if sys.argv[1].endswith(".json"):
        spec = json.load(open(sys.argv[1]))
        os.makedirs(sys.argv[2], exist_ok=True)
        for name, s in spec.items():
            n, size = build(s["ttf"], s["px"], os.path.join(sys.argv[2], name + ".ifnt"), s.get("charset", "latin"), s.get("threshold", 110))
            print(f"{name:14s} {s['ttf']:26s} {s['px']:3d}px  {n:4d} glyphs  {size // 1024:4d} KB")
    else:
        print(build(sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "latin"))
