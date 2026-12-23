#!/usr/bin/env python3
"""deckc: compile .deck.md files (format: docs/DECK_FORMAT.md) into device decks.

usage: deckc.py SRC.deck.md [SRC2 ...] --out OUTDIR [--check]
Writes OUTDIR/<id>/deck.json plus converted images (OUTDIR/<id>/img/*.ib) and copies play/*.lua scripts.
Images may be local paths (relative to the .md file) or http(s) URLs (downloaded once into ~/.cache/inky-deckc).
--check only parses and reports problems.
"""
import argparse, hashlib, json, os, re, shutil, struct, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import inkimg  # noqa: E402

CARD_TYPES = {"title", "text", "quote", "poem", "image", "comic", "list", "reveal", "choice", "oracle", "script"}
LIST_KEYS = {"item": "items", "option": "options", "panel": "panels", "say": "say"}
STYLES = {"manuscript", "gothic", "terminal", "cabinet", "inscription", "classic", "plain"}
KEY_RE = re.compile(r"^([a-z_][a-z0-9_]*):\s?(.*)$")
POSITIONS = {"tl", "tc", "tr", "ml", "mc", "mr", "bl", "bc", "br"}
BALLOONS = {"speech", "thought", "shout", "whisper", "box"}


class DeckError(Exception):
    pass


def scalar(v):
    v = v.strip()
    if v in ("true", "yes"): return True
    if v in ("false", "no"): return False
    if re.fullmatch(r"-?\d+", v): return int(v)
    if re.fullmatch(r"-?\d+\.\d+", v): return float(v)
    return v.replace("\\n", "\n")


def kv_words(v):
    """'tower seed=3 at=left lightning' -> {'kind': 'tower', 'seed': 3, 'at': 'left', 'lightning': True}"""
    out = {}
    for i, w in enumerate(v.split()):
        if "=" in w:
            k, x = w.split("=", 1); out[k] = scalar(x)
        elif i == 0:
            out["kind"] = w
        else:
            out[w] = True
    return out


def parse_say(v, n):
    if "|" in v:
        head, text = v.split("|", 1)
    else:
        head, text = "", v
    b = {"text": text.strip().replace("\\n", "\n")}
    for w in head.split():
        if w in POSITIONS: b["at"] = w
        elif w in BALLOONS: b["kind"] = w
        elif w in ("left", "right", "none"): b["tail"] = w
        elif w.startswith("width="): b["width"] = float(w[6:])
    b.setdefault("at", ["tl", "tr", "bl", "br"][n % 4])
    return b


def set_field(obj, key, val, where):
    if key == "say":
        obj.setdefault("say", []).append(parse_say(val, len(obj.get("say", []))))
        return
    if key == "option":
        label, _, target = val.partition("->")
        obj.setdefault("options", []).append({"label": label.strip(), "go": target.strip() or "+1"})
        return
    if key == "item":
        obj.setdefault("items", []).append(scalar(val) if not isinstance(scalar(val), bool) else val)
        return
    if key in ("art",) and " " in val.strip():
        obj[key] = kv_words(val); return
    if key == "args":
        obj[key] = {k: scalar(x) for k, x in (w.split("=", 1) for w in val.split() if "=" in w)}
        return
    if key in ("rows", "heights"):
        try:
            obj[key] = json.loads(val)
        except ValueError:
            raise DeckError(f"{where}: {key} must be JSON, e.g. [[1,1],[2,1]]")
        return
    obj[key] = scalar(val)


def parse_block(lines, where):
    """fields (key: value, panel: + indented fields), then a blank line, then the body"""
    obj, i, cur = {}, 0, None
    while i < len(lines):
        ln = lines[i]
        if not ln.strip():
            break
        if ln.startswith(("  ", "\t")) and cur is not None:
            m = KEY_RE.match(ln.strip())
            if not m: raise DeckError(f"{where}: can't read panel line '{ln.strip()}'")
            set_field(cur, m.group(1), m.group(2), where)
        else:
            m = KEY_RE.match(ln)
            if not m:
                break   # not a field: the body starts here (no blank line needed)
            k, v = m.group(1), m.group(2)
            if k == "panel":
                cur = {}
                obj.setdefault("panels", []).append(cur)
                if v.strip():
                    for part in v.split(";"):
                        mm = KEY_RE.match(part.strip())
                        if mm: set_field(cur, mm.group(1), mm.group(2), where)
            else:
                cur = None
                set_field(obj, k, v, where)
        i += 1
    # option: and item: lines may also follow the body text
    rest = []
    for ln in lines[i:]:
        m = KEY_RE.match(ln)
        if m and m.group(1) in ("option", "item"):
            set_field(obj, m.group(1), m.group(2), where)
        else:
            rest.append(ln)
    body = "\n".join(rest).strip("\n")
    return obj, body


def parse(text, path):
    deck, stack, card, buf = None, None, None, []
    where = os.path.basename(path)
    warnings = []

    def flush():
        nonlocal buf
        target = card if card is not None else (stack if stack is not None else deck)
        if target is None:
            buf = []; return
        fields, body = parse_block(buf, f"{where}: {target.get('_where', '')}")
        for k, v in fields.items():
            if k in ("items", "options", "panels", "say") and k in target:
                target[k].extend(v)
            else:
                target[k] = v
        if body:
            body = body.replace("**", "").replace("__", "")   # no inline bold on e-paper fonts: drop the markers
            if card is not None:
                key = "text" if card.get("type") in ("poem", "quote") else ("answer" if card.get("type") == "reveal" and "question" in card else "body")
                card[key] = (card.get(key, "") + "\n\n" + body).strip() if card.get(key) else body
            elif stack is not None:
                stack["intro"] = body
            else:
                deck["description"] = body
        buf = []

    for n, line in enumerate(text.splitlines(), 1):
        if line.startswith("# ") and deck is None:
            deck = {"title": line[2:].strip(), "stacks": [], "_where": f"line {n}"}
            continue
        if line.startswith("## "):
            flush(); card = None
            stack = {"title": line[3:].strip(), "cards": [], "_where": f"line {n}"}
            if deck is None: raise DeckError(f"{where}:{n}: a group (##) before the deck title (#)")
            deck["stacks"].append(stack)
            continue
        if line.startswith("### "):
            flush()
            t = line[4:].strip().lower()
            if t not in CARD_TYPES:
                raise DeckError(f"{where}:{n}: unknown card type '{t}' (one of: {', '.join(sorted(CARD_TYPES))})")
            if stack is None:
                raise DeckError(f"{where}:{n}: a card (###) before any group (##)")
            card = {"type": t, "_where": f"line {n}"}
            stack["cards"].append(card)
            continue
        if line.startswith("<!--") and line.rstrip().endswith("-->"):
            continue
        buf.append(line)
    flush()
    if deck is None:
        raise DeckError(f"{where}: no '# Deck title' line")
    if deck.get("style", "classic") not in STYLES:
        warnings.append(f"style '{deck.get('style')}' unknown; the device will use classic")
    # text under a group heading, before its first card, becomes an opening text card
    for st in deck["stacks"]:
        intro = st.pop("intro", None)
        if intro:
            st["cards"].insert(0, {"type": "text", "body": intro, "_where": st.get("_where", "")})
    ids = set()
    for si, st in enumerate(deck["stacks"], 1):
        st.setdefault("id", re.sub(r"[^a-z0-9]+", "-", st["title"].lower()).strip("-")[:40] or f"g{si}")
        if st["id"] in ids: st["id"] = f"{st['id']}-{si}"
        ids.add(st["id"])
        if not st["cards"]:
            warnings.append(f"group '{st['title']}' has no cards")
        if len(st["cards"]) > 120:
            warnings.append(f"group '{st['title']}' has {len(st['cards'])} cards (split long stories into chapters)")
    sysdir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "firmware", "lua", "sys")
    arts, plays, types = known_names(sysdir)
    for st in deck["stacks"]:
        for c in st["cards"]:
            where = f"'{st['title']}' ({c.get('type')})"
            if types and c.get("type") not in types:
                warnings.append(f"{where}: unknown card type")
            for a in [c.get("art")] + [p.get("art") for p in c.get("panels", [])] + [c.get("back")]:
                k = a.get("kind") if isinstance(a, dict) else a
                if k and arts and k not in arts:
                    warnings.append(f"{where}: unknown art '{k}' (known: {', '.join(sorted(arts))})")
            if c.get("type") == "script" and plays:
                src = str(c.get("src", ""))
                if "/" not in src and src not in plays:
                    warnings.append(f"{where}: no built-in script '{src}' (known: {', '.join(sorted(plays))})")
            for o in c.get("options", []):
                g = o["go"].split(":")[0]
                if g not in ids and g not in ("+1", "-1", "end", "next-group"):
                    warnings.append(f"choice in '{st['title']}' jumps to unknown group '{g}'")
    return deck, warnings


def known_names(sysdir):
    """Art kinds, built-in scripts and card types the firmware ships, read from its Lua sources."""
    try:
        src = open(os.path.join(sysdir, "lib", "art.lua"), encoding="utf-8").read()
        arts = set(re.findall(r"^function art\.([a-zA-Z_]+)", src, re.M)) - {"draw", "moonPhase", "moonName"}
        plays = {f[:-4] for f in os.listdir(os.path.join(sysdir, "play")) if f.endswith(".lua")}
        types = {f[:-4] for f in os.listdir(os.path.join(sysdir, "cards")) if f.endswith(".lua")}
        return arts, plays, types
    except OSError:
        return set(), set(), set()


def strip_private(o):
    if isinstance(o, dict):
        return {k: strip_private(v) for k, v in o.items() if not k.startswith("_")}
    if isinstance(o, list):
        return [strip_private(v) for v in o]
    return o


UA = "inky-deck-builder/1.0 (https://github.com/fuzzhawk/inky; public-domain illustrations for a personal e-reader)"
_last_fetch = [0.0]


def wikimedia_candidates(url):
    """Wikimedia asks bots for standard thumbnail sizes rather than originals (it answers 429 otherwise).
    For an original on upload.wikimedia.org, try the 960 px and 500 px thumbnails first; a thumbnail wider than
    the original is refused at once, so small files fall through to the next size, and finally the original."""
    m = re.match(r"(https://upload\.wikimedia\.org/wikipedia/(?:commons|en))/([0-9a-f])/([0-9a-f]{2})/([^/?#]+)$", url)
    if not m:
        return [url]
    base, a, ab, name = m.groups()
    ext = ".png" if name.lower().endswith((".svg", ".tif", ".tiff")) else ""
    return [f"{base}/thumb/{a}/{ab}/{name}/{w}px-{name}{ext}" for w in (960, 500)] + [url]


def resolve_commons(ref):
    """'commons:File name.jpg' -> a direct thumbnail URL on upload.wikimedia.org (960 px wide, or the original
    when it is smaller), looked up once with the Wikipedia API and remembered in the download cache."""
    import json as _json, time, urllib.parse, urllib.error
    name = ref.split(":", 1)[1].strip()
    if name.lower().startswith("file:"): name = name[5:]
    name = name.replace("_", " ")
    cache = os.path.join(os.path.expanduser("~"), ".cache", "inky-deckc")
    os.makedirs(cache, exist_ok=True)
    memo_path = os.path.join(cache, "commons.json")
    memo = _json.load(open(memo_path)) if os.path.exists(memo_path) else {}
    if name in memo:
        return memo[name]
    q = urllib.parse.urlencode({"action": "query", "titles": "File:" + name, "prop": "imageinfo", "iiprop": "url|size",
                                "iiurlwidth": 960, "format": "json", "formatversion": "2"})
    for attempt in range(3):
        try:
            req = urllib.request.Request("https://en.wikipedia.org/w/api.php?" + q, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=60) as r:
                d = _json.load(r)
            break
        except urllib.error.HTTPError as e:
            if e.code not in (429, 500, 502, 503, 504): raise
            if attempt == 2:
                # The API is rate-limiting us: Commons file paths are fixed (md5 of the name), so go straight to
                # upload.wikimedia.org, whose thumbnails fetch() tries first. Not remembered: the API may answer later.
                import hashlib as _h
                fn = name.replace(" ", "_")
                h = _h.md5(fn.encode("utf-8")).hexdigest()
                return f"https://upload.wikimedia.org/wikipedia/commons/{h[0]}/{h[:2]}/{urllib.parse.quote(fn)}"
            time.sleep(3 * 2 ** attempt)
    page = d["query"]["pages"][0]
    ii = (page.get("imageinfo") or [None])[0]
    if not ii:
        raise DeckError(f"no such file on Wikimedia Commons: {name}")
    url = ii.get("thumburl") if ii.get("width", 0) > 960 else ii["url"]
    url = (url or ii["url"]).split("?")[0].replace("://thumb.wikimedia.org/", "://upload.wikimedia.org/")
    memo[name] = url
    _json.dump(memo, open(memo_path, "w"), indent=0, ensure_ascii=False)
    return url


def fetch(url):
    """Download once into ~/.cache/inky-deckc (CI caches that folder). Polite: one request a second,
    and 429/503 answers are retried with backoff, as Wikimedia asks of bots."""
    import time, urllib.error
    url = url.replace("://thumb.wikimedia.org/", "://upload.wikimedia.org/")
    cache = os.path.join(os.path.expanduser("~"), ".cache", "inky-deckc")
    os.makedirs(cache, exist_ok=True)
    p = os.path.join(cache, hashlib.sha1(url.encode()).hexdigest()[:16] + os.path.splitext(url.split("?")[0])[1][:5])
    if os.path.exists(p):
        return p
    last = None
    for cand in wikimedia_candidates(url):
        for attempt in range(6):
            wait = 1.0 - (time.time() - _last_fetch[0])
            if wait > 0: time.sleep(wait)
            _last_fetch[0] = time.time()
            try:
                req = urllib.request.Request(cand, headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=90) as r, open(p + ".part", "wb") as f:
                    f.write(r.read())
                os.replace(p + ".part", p)
                return p
            except urllib.error.HTTPError as e:
                last = e
                if e.code not in (429, 500, 502, 503, 504): break      # e.g. thumbnail wider than the original: next size
                if "robot policy" in str(e.reason) or "w.wiki/GHai" in str(e.reason): break  # refused size, not a busy server
                ra = e.headers.get("Retry-After") if e.headers else None
                time.sleep(min(60, float(ra) if ra and ra.isdigit() else 3 * 2 ** attempt))
            except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
                last = e
                time.sleep(3 * 2 ** attempt)
    raise last


def convert_images(deck, srcdir, outdir, log):
    os.makedirs(os.path.join(outdir, "img"), exist_ok=True)
    done, failed = {}, []

    def conv(ref, gray, w, h, fit):
        if not ref or ref.endswith(".ib") and not ref.startswith("http"):
            if ref and not ref.startswith(("sys/", "decks/")):
                src = os.path.join(srcdir, ref)
                if os.path.exists(src):
                    os.makedirs(os.path.dirname(os.path.join(outdir, ref)), exist_ok=True)
                    shutil.copy(src, os.path.join(outdir, ref))
            return ref
        key = (ref, gray, w, h, fit)
        if key in done: return done[key]
        # options after '#': crop=l,t,r,b (fractions of the picture), focus=x,y (what 'cover' keeps), contrast=1.2,
        # levels=1 (stretch tones, clipping 1 % at each end), gamma=0.7 (below 1 lightens mid-tones)
        opts = {}
        if "#" in ref:
            ref, frag = ref.split("#", 1)
            for part in frag.split("&"):
                k, _, v = part.partition("=")
                try: opts[k.strip()] = [float(x) for x in v.split(",")]
                except ValueError: raise DeckError(f"bad image option {part!r} in {key[0]}")
            if "crop" in opts and (len(opts["crop"]) != 4 or not 0 <= opts["crop"][0] < opts["crop"][2] <= 1 or not 0 <= opts["crop"][1] < opts["crop"][3] <= 1):
                raise DeckError(f"crop needs four fractions left,top,right,bottom: {key[0]}")
        if ref.startswith(("http://", "https://", "commons:")):
            try:
                src = fetch(resolve_commons(ref) if ref.startswith("commons:") else ref)
            except Exception as e:      # one unreachable picture shouldn't sink the deck: the card shows without it
                log(f"  WARNING: could not download {ref}: {e}")
                failed.append(ref)
                done[key] = None
                return None
        else:
            src = os.path.join(srcdir, ref)
        if not os.path.exists(src):
            raise DeckError(f"image not found: {ref}")
        base = re.sub(r"[^a-zA-Z0-9]+", "-", os.path.splitext(os.path.basename(ref.split("?")[0]))[0])[:40]
        name = f"img/{base}-{hashlib.sha1(repr(key).encode()).hexdigest()[:6]}.ib"
        size, n = inkimg.convert(src, os.path.join(outdir, name), w, h, 2 if gray else 1, fit,
                                 opts.get("contrast", [1.0])[0], opts.get("crop"), opts.get("focus"),
                                 opts.get("levels", [None])[0], opts.get("gamma", [None])[0])
        log(f"  {ref} -> {name} ({size[0]}x{size[1]}, {'gray' if gray else '1-bit'}, {n // 1024} KB)")
        done[key] = name
        return name

    for st in deck["stacks"]:
        for c in st["cards"]:
            gray = bool(c.get("gray"))
            if c.get("image"):
                bleed = c.get("bleed")
                # convert at the size the card shows it: shrinking a dithered picture on the device blurs it
                w, h = (480, 800) if bleed else (412, 247) if c.get("type") == "text" else (412, 520)
                c["image"] = conv(c["image"], gray, w, h, c.get("fit", "cover" if bleed else "contain"))
            for p in c.get("panels", []):
                if p.get("image"):
                    n = len(c.get("panels", []))
                    pw, ph = (412, 560) if n <= 1 else (412, 280) if n <= 3 else (204, 200)
                    p["image"] = conv(p["image"], bool(p.get("gray") or gray), pw, ph, p.get("fit", "cover"))
                    if p["image"] is None: del p["image"]
            if "image" in c and c["image"] is None: del c["image"]
    if failed:
        log(f"  WARNING: {len(failed)} picture(s) could not be downloaded; those cards show without them")


def symbol_glyphs(sysdir):
    """Code points the firmware's symbols font actually contains (characters the source TTF lacks are skipped)."""
    try:
        d = open(os.path.join(sysdir, "fonts", "symbols.ifnt"), "rb").read()
        n = struct.unpack("<H", d[8:10])[0]
        return {struct.unpack("<I", d[12 + i * 16:16 + i * 16])[0] for i in range(n)}
    except (OSError, struct.error):
        return None


def build(path, out, check=False, log=print):
    text = open(path, encoding="utf-8").read()
    deck, warnings = parse(text, path)
    glyphs = symbol_glyphs(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "firmware", "lua", "sys"))
    if glyphs and deck.get("mark") and any(ord(c) not in glyphs for c in deck["mark"]):
        warnings.append(f"mark {deck['mark']!r} is not in the device's symbols font: it will show as '?'")
    did = deck.get("id") or re.sub(r"\.deck\.md$|\.md$", "", os.path.basename(path))
    deck["id"] = did
    for w in warnings: log(f"  warning: {w}")
    if check:
        return did, deck
    outdir = os.path.join(out, did)
    if os.path.exists(outdir): shutil.rmtree(outdir)
    os.makedirs(outdir)
    srcdir = os.path.dirname(os.path.abspath(path))
    convert_images(deck, srcdir, outdir, log)
    play = os.path.join(srcdir, "play")
    if os.path.isdir(play):
        shutil.copytree(play, os.path.join(outdir, "play"))
    deck = strip_private(deck)
    # build: a hash of everything in the deck, so the phone app can tell whether the device's copy is current
    h = hashlib.sha1(json.dumps(deck, sort_keys=True, ensure_ascii=False).encode())
    for root, _, files in sorted(os.walk(outdir)):
        for fn in sorted(files):
            h.update(fn.encode()); h.update(open(os.path.join(root, fn), "rb").read())
    deck["build"] = h.hexdigest()[:12]
    with open(os.path.join(outdir, "deck.json"), "w", encoding="utf-8") as f:
        json.dump(deck, f, ensure_ascii=False, separators=(",", ":"))
    # meta.json: what inky's home page needs, so it never has to decode every deck.json (some are ~200 KB)
    meta = {k: deck[k] for k in ("title", "subtitle", "style", "mark", "short", "order", "week", "shelf", "hidden", "description", "build") if k in deck}
    meta["groups"] = len(deck["stacks"]); meta["cards"] = sum(len(s["cards"]) for s in deck["stacks"])
    meta["sids"] = [s.get("id") or f"s{i + 1}" for i, s in enumerate(deck["stacks"])]
    with open(os.path.join(outdir, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, separators=(",", ":"))
    n = sum(len(s["cards"]) for s in deck["stacks"])
    log(f"{did}: {len(deck['stacks'])} groups, {n} cards -> {outdir}")
    return did, deck


def write_index(out):
    """The deck feed for sync, for every deck folder under out:
    index.json  every deck with its files and sizes (the phone app reads this)
    feed.json   the same without the file lists, small enough for inky to read on its own
    ID/files.json  one deck's file list, which inky fetches only for decks it needs"""
    decks = []
    for did in sorted(os.listdir(out)):
        d = os.path.join(out, did)
        if not os.path.isfile(os.path.join(d, "deck.json")): continue
        meta = json.load(open(os.path.join(d, "deck.json"), encoding="utf-8"))
        files = []
        for root, _, fns in sorted(os.walk(d)):
            for fn in sorted(fns):
                rel = os.path.relpath(os.path.join(root, fn), d).replace(os.sep, "/")
                if rel == "files.json": continue
                files.append({"path": rel, "size": os.path.getsize(os.path.join(root, fn))})
        files.sort(key=lambda f: f["path"] == "deck.json")   # deck.json last: a half-synced deck never looks complete
        cards = sum(len(s.get("cards", [])) for s in meta.get("stacks", []))
        decks.append({"id": did, "title": meta.get("title", did), "subtitle": meta.get("subtitle", ""), "build": meta.get("build", ""),
                      "week": meta.get("week", ""), "hidden": bool(meta.get("hidden")), "groups": len(meta.get("stacks", [])), "cards": cards,
                      "bytes": sum(f["size"] for f in files), "files": files})
    compact = {"ensure_ascii": False, "separators": (",", ":")}
    for d in decks:
        with open(os.path.join(out, d["id"], "files.json"), "w", encoding="utf-8") as f:
            json.dump({"id": d["id"], "build": d["build"], "files": d["files"]}, f, **compact)
    with open(os.path.join(out, "index.json"), "w", encoding="utf-8") as f:
        json.dump({"format": 1, "decks": decks}, f, **compact)
    lite = [{k: v for k, v in d.items() if k != "files"} | {"nfiles": len(d["files"])} for d in decks]
    with open(os.path.join(out, "feed.json"), "w", encoding="utf-8") as f:
        json.dump({"format": 2, "decks": lite}, f, **compact)
    print(f"index: {len(decks)} decks -> {os.path.join(out, 'index.json')} "
          f"({os.path.getsize(os.path.join(out, 'index.json')) // 1024} KB; feed.json {os.path.getsize(os.path.join(out, 'feed.json')) // 1024} KB)")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src", nargs="*"); ap.add_argument("--out", default="out/decks"); ap.add_argument("--check", action="store_true")
    ap.add_argument("--index", action="store_true", help="also write OUT/index.json for the phone app's deck sync")
    a = ap.parse_args()
    bad = 0
    for s in a.src:
        try:
            build(s, a.out, a.check)
        except DeckError as e:
            print(f"error: {e}", file=sys.stderr); bad += 1
    if a.index and not a.check: write_index(a.out)
    sys.exit(1 if bad else 0)
