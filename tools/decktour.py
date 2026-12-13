#!/usr/bin/env python3
"""decktour: render every card (and every page) of compiled decks in the simulator, as a contact sheet per deck.

usage: decktour.py SIM_BINARY OUT_DIR DECK_DIR [DECK_DIR ...]
Each DECK_DIR is a compiled deck (from deckc.py). Writes OUT_DIR/<id>-NNN.png and OUT_DIR/<id>-sheet-K.png,
and prints any warnings or errors the device logged while showing them.
"""
import json, os, shutil, subprocess, sys

def main():
    sim, out, decks = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(out, exist_ok=True)
    sd = os.path.join(out, "sd"); shutil.rmtree(sd, ignore_errors=True); os.makedirs(os.path.join(sd, "inky", "decks"))
    lines = ["wait 300"]
    for d in decks:
        did = os.path.basename(d.rstrip("/"))
        shutil.copytree(d, os.path.join(sd, "inky", "decks", did))
        deck = json.load(open(os.path.join(d, "deck.json")))
        # open the deck by id from the home page's list
        lines.append(f'eval local h=require("app").stack[1]; for _,dk in ipairs(h.decks) do if dk.id=="{did}" then require("app").push(require("deckview").new(dk)) end end; return "open"')
        lines.append("wait 400")
        n = 0
        for st in deck["stacks"]:
            sid = st.get("id")
            for ci, _ in enumerate(st["cards"], 1):
                lines.append(f'eval require("app").stack[2]:jump("{sid}:{ci}"); return "j"')
                lines.append("wait 300")
                for pg in range(4):   # up to 4 pages per card
                    lines.append(f"shot {did}-{n:03d}.png"); n += 1
                    lines.append(f'eval local s=require("app").stack[2]; if s.pg < s.pages then s:move(1); return "more" end; return "last"')
                    lines.append("wait 300")
        lines.append("btn home"); lines.append("wait 300")
    script = os.path.join(out, "tour.txt"); open(script, "w").write("\n".join(lines) + "\n")
    r = subprocess.run([sim, script], cwd=out, env=dict(os.environ, INKY_SD=sd, INKY_QUIET="1"), capture_output=True, text=True)
    # keep one shot per page: drop shots that repeat the previous one (the card had fewer than 4 pages)
    from PIL import Image
    shots = sorted(f for f in os.listdir(out) if f.endswith(".png") and "-sheet" not in f)
    kept, prev = [], None
    for f in shots:
        im = Image.open(os.path.join(out, f)); b = im.tobytes()
        if prev is not None and b == prev[1] and f.split("-")[0] == prev[0]: os.remove(os.path.join(out, f)); continue
        prev = (f.split("-")[0], b); kept.append(f)
    for did in sorted({f.split("-")[0] for f in kept}):
        fs = [f for f in kept if f.startswith(did + "-")]
        for k in range(0, len(fs), 12):
            S = Image.new("L", (6 * 240, 2 * 400), 128)
            for i, f in enumerate(fs[k:k + 12]):
                S.paste(Image.open(os.path.join(out, f)).resize((240, 400)), ((i % 6) * 240, (i // 6) * 400))
            S.save(os.path.join(out, f"{did}-sheet-{k // 12}.png"))
    errs = [l for l in r.stderr.splitlines() if "] E " in l or "] W " in l]
    print("\n".join(errs) or "no warnings or errors")
    print(f"{len(kept)} pages; sheets in {out}")
    if r.returncode != 0 or any("] E " in l for l in errs):
        print(f"deck tour FAILED (simulator exit {r.returncode})")
        sys.exit(1)

if __name__ == "__main__":
    main()
