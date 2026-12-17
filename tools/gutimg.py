#!/usr/bin/env python3
"""List (and preview) the illustrations in a Project Gutenberg book, for use in decks.

  gutimg.py list BOOK_ID                 plates with caption, artist and ready-to-use image URL
  gutimg.py sheet BOOK_ID OUT.png [N..]  numbered contact sheet (optionally only plates N..)
  gutimg.py search WORDS                 find illustrated books (gutendex)

Gutenberg books are public domain in the US; plates keep their artist's credit in the caption.
"""
import html, json, os, re, sys, time, hashlib, urllib.request, urllib.parse
UA = "inky-deck-builder/1.0 (https://github.com/fuzzhawk/inky; personal e-reader)"
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "inky-gutimg")

def fetch(url):
    os.makedirs(CACHE, exist_ok=True)
    p = os.path.join(CACHE, hashlib.sha1(url.encode()).hexdigest()[:16])
    if not os.path.exists(p):
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=90) as r: data = r.read()
        open(p, "wb").write(data)
    return open(p, "rb").read()

def plates(book):
    base = f"https://www.gutenberg.org/cache/epub/{book}/"
    s = fetch(base + f"pg{book}-images.html").decode("utf-8", "replace")
    out = []
    for m in re.finditer(r"<img\b[^>]*>", s):
        tag = m.group(0); src = re.search(r'src="([^"]+)"', tag)
        if not src: continue
        src = src.group(1); w = re.search(r'width="(\d+)"', tag); h = re.search(r'height="(\d+)"', tag)
        alt = re.search(r'alt="([^"]*)"', tag)
        after = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s[m.end():m.end() + 300]))).strip()
        if re.search(r"logo|title|decor|orn|cap|initial|tail|head", src, re.I) and not alt: continue
        out.append({"src": src, "url": urllib.parse.urljoin(base, src), "w": int(w.group(1)) if w else 0, "h": int(h.group(1)) if h else 0,
                    "alt": html.unescape(alt.group(1)) if alt else "", "after": after[:110]})
    return [p for p in out if max(p["w"], p["h"]) >= 300 or not p["w"]]

def sheet(rows, out, start=1):
    from PIL import Image, ImageDraw
    cols = 6; n = len(rows); S = Image.new("L", (cols * 200, ((n + cols - 1) // cols) * 215), 255); d = ImageDraw.Draw(S)
    for i, r in enumerate(rows):
        try:
            import io; im = Image.open(io.BytesIO(fetch(r["url"]))).convert("L"); im.thumbnail((190, 190))
        except Exception: im = Image.new("L", (190, 30), 255)
        x, y = (i % cols) * 200, (i // cols) * 215; S.paste(im, (x + 5, y + 3)); d.text((x + 5, y + 198), str(start + i), fill=0)
    S.save(out)

if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "list":
        for i, p in enumerate(plates(a[1]), 1): print(f"{i:3d} {p['url']} {p['w']}x{p['h']} | {p['alt'][:60]} | {p['after']}")
    elif a and a[0] == "sheet":
        rows = plates(a[1]); lo = int(a[3]) if len(a) > 3 else 1; hi = int(a[4]) if len(a) > 4 else len(rows)
        sheet(rows[lo - 1:hi], a[2], lo)
    elif a and a[0] == "search":
        d = json.loads(fetch("https://gutendex.com/books/?search=" + urllib.parse.quote(" ".join(a[1:]))))
        for b in d["results"]: print(b["id"], b["title"][:80], "|", ", ".join(x["name"] for x in b["authors"])[:40])
    else: print(__doc__)
