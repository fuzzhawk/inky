#!/usr/bin/env python3
"""Find public-domain / openly licensed illustrations for decks.

  pdimg.py list ARTICLE [ARTICLE ...]       pictures used in these English Wikipedia articles, with licence,
                                            artist, date and a ready-to-use image URL (960 px wide)
  pdimg.py sheet OUT.png ARTICLE [...]      the same, as a numbered contact sheet to look at
  pdimg.py info FILE [FILE ...]             details for named files ("File:Foo.jpg")

Uses the Wikipedia API (it also describes Commons files). Only free licences are listed: public domain,
CC0, CC BY, CC BY-SA. Put the artist and licence in the card's caption or the group's source.
"""
import json, os, re, sys, time, io, hashlib, urllib.parse, urllib.request
UA = "inky-deck-builder/1.0 (https://github.com/fuzzhawk/inky; public-domain illustrations for a personal e-reader)"
API = "https://en.wikipedia.org/w/api.php"
FREE = re.compile(r"public domain|^pd|cc0|cc[- ]by|cc[- ]by[- ]sa|no restrictions|attribution", re.I)
WIDTH = 960   # a standard Wikimedia thumbnail size (others are rate-limited); the screen is 480 px wide

def get(params):
    params = dict(params, format="json", formatversion="2")
    url = API + "?" + urllib.parse.urlencode(params)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=60) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code in (429, 503) and attempt < 4: time.sleep(3 * (attempt + 1)); continue
            raise

def strip(h): return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", h or "")).strip()

def info(titles):
    out = []
    for i in range(0, len(titles), 40):
        d = get({"action": "query", "titles": "|".join(titles[i:i + 40]), "prop": "imageinfo",
                 "iiprop": "url|size|extmetadata|mime", "iiurlwidth": WIDTH})
        for p in d["query"]["pages"]:
            ii = (p.get("imageinfo") or [None])[0]
            if not ii or not ii.get("mime", "").startswith("image/") or ii["mime"] == "image/svg+xml" and False: continue
            m = ii.get("extmetadata", {})
            lic = strip(m.get("LicenseShortName", {}).get("value", ""))
            out.append({"file": p["title"], "w": ii.get("width"), "h": ii.get("height"), "mime": ii.get("mime"),
                        "url": (ii.get("thumburl") if ii.get("width", 0) > WIDTH else ii.get("url") or "").split("?")[0].replace("//thumb.wikimedia.org/", "//upload.wikimedia.org/"),
                        "licence": lic, "free": bool(FREE.search(lic)),
                        "artist": strip(m.get("Artist", {}).get("value", ""))[:80],
                        "date": strip(m.get("DateTimeOriginal", {}).get("value", ""))[:40],
                        "desc": strip(m.get("ImageDescription", {}).get("value", ""))[:160]})
    return out

def article_files(article):
    d = get({"action": "query", "titles": article, "prop": "images", "imlimit": "max", "redirects": 1})
    files = []
    for p in d["query"]["pages"]:
        for im in p.get("images", []):
            t = im["title"]
            if re.search(r"\.(jpe?g|png|tiff?|gif)$", t, re.I) and not re.search(r"icon|logo|symbol|flag|edit-|commons-logo|wiki|padlock|question_book|ambox|crystal", t, re.I):
                files.append(t)
    return files

def listing(articles):
    seen, rows = set(), []
    for a in articles:
        fs = [f for f in article_files(a) if f not in seen]; seen.update(fs)
        for r in info(fs):
            r["article"] = a
            if r["free"] and (r["w"] or 0) >= 300: rows.append(r)
    return rows

def sheet(out, rows):
    from PIL import Image, ImageDraw
    thumbs = []
    for i, r in enumerate(rows):
        u = r["url"]
        c = os.path.join(os.path.dirname(out), "cache"); os.makedirs(c, exist_ok=True)
        p = os.path.join(c, hashlib.sha1(u.encode()).hexdigest()[:16])
        try:
            if not os.path.exists(p):
                with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": UA}), timeout=60) as resp: open(p, "wb").write(resp.read())
                time.sleep(1.0)
            im = Image.open(p).convert("L"); im.thumbnail((230, 230))
        except Exception as e:
            im = Image.new("L", (230, 60), 255); ImageDraw.Draw(im).text((4, 4), "fetch failed", fill=0)
        thumbs.append(im)
    cols = 5; rows_n = (len(thumbs) + cols - 1) // cols
    S = Image.new("L", (cols * 240, max(1, rows_n) * 260), 255); d = ImageDraw.Draw(S)
    for i, im in enumerate(thumbs):
        x, y = (i % cols) * 240, (i // cols) * 260
        S.paste(im, (x + 5, y + 5)); d.text((x + 5, y + 240), str(i + 1), fill=0)
    S.save(out)

if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "list":
        for i, r in enumerate(listing(sys.argv[2:]), 1):
            print(f"{i:3d} {r['file'][5:70]} | {r['w']}x{r['h']} | {r['licence']} | {r['artist'][:40]} | {r['date'][:20]}\n    {r['url']}\n    {r['desc'][:150]}")
    elif cmd == "sheet":
        rows = listing(sys.argv[3:])
        for i, r in enumerate(rows, 1):
            print(f"{i:3d} {r['file'][5:70]} | {r['w']}x{r['h']} | {r['licence']} | {r['artist'][:40]} | {r['date'][:20]}\n    {r['url']}\n    {r['desc'][:150]}")
        sheet(sys.argv[2], rows)
    elif cmd == "info":
        for r in info([t if t.startswith("File:") else "File:" + t for t in sys.argv[2:]]):
            print(json.dumps(r, ensure_ascii=False))
    else:
        print(__doc__)
