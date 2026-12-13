# Deploying inky v2

Everything is built by GitHub Actions and served from **https://fuzzhawk.github.io/inky/**. You need Chrome on the Mac and the Android app, and nothing else.

> **Status:** v2 runs in the simulator, and CI tests every deck and game there. **It has not yet run on the X4 Pro.** The hardware layer is the same one gen 1 used on the device, but the Lua runtime, fonts and decks are new. Expect a round of fixes after the first boot.

## 1. Flash

1. Open https://fuzzhawk.github.io/inky/ in Chrome and plug the X4 Pro straight into the Mac, not through a hub.
2. **Connect.**
3. If you don't have one yet, make a backup first: **Back up full flash**.
4. Choose **inky firmware (16 MB flash)** and **Flash**. Wait for "every piece matched the chip's MD5" and **Flashed ✓**.
5. Press **Reset** on the top edge.

Other images on the same page:

| Image | When |
|---|---|
| **inky gen 1 (fallback, 16 MB)** | The last working gen-1 build (native C++ apps), if v2 misbehaves. It's also on the repo's `gen1` tag. |
| **probe: hardware discovery** | For bring-up and diagnostics ([BRINGUP.md](BRINGUP.md)). |
| **Local file at 0x0** | Your backup: restores the stock firmware exactly. |

If the page can't connect because the device is stuck, hold **Previous page** while pressing **Reset**. This puts the chip into download mode. Then **Connect** again.

## 2. First boot

With an SD card in, inky creates `/inky/` on it. The home page shows:
- the date and moon phase;
- **Library** (empty until you send books);
- the **deck list**. Only the built-in test deck is there until you sync.

Without an SD card, inky still runs from its built-in files, but can't save anything.

To watch the first boot, open the flasher's **Monitor** and **Save log**. Send that log if anything looks wrong. [LOGGING.md](LOGGING.md) explains it.

## 3. Pair the phone

1. On inky: home → **☍ phone**. It starts Wi-Fi and shows a 4-digit code. With no Wi-Fi saved, it creates a network called **inky-setup**; join that from the phone first.
2. In the app: **Find inky** (or type the address shown) → enter the code → **Pair**.
3. **Home Wi-Fi** → enter your network → **Save on device**. Next time, inky joins it directly.

## 4. Get content on

- **Decks:** **This week's decks → Sync decks**. The app downloads the deck feed (`/inky/decks/index.json` on the Pages site) and sends only the decks that changed.
- **Books:** **Send a book** (EPUB, FB2, HTML, TXT, text PDF), or **Send a PDF as pages** for scanned or complex PDFs (rendered on the phone).
- **Scripts:** **Files** → edit or upload anything under `sys/` → **Save and reload**. See [PLATFORM.md](PLATFORM.md#changing-the-ui-without-reflashing).

## 5. New content every week

Decks are plain text files in the repo: `decks/<id>/<id>.deck.md`.

1. **Write a deck.** Paste [DECK_FORMAT.md](DECK_FORMAT.md) into Claude with a subject ("a 6-group deck on the history of automata, manuscript style"), or ask for one in a Claude Code session on this repo.
2. **Add it.** In the repo on GitHub: **Add file → Create new file** → `decks/automata/automata.deck.md` → paste → commit to `main`. Or let the Claude Code session commit it.
3. **CI builds it.** It:
   - checks the deck;
   - downloads and dithers its pictures;
   - screenshots every page in the simulator;
   - plays its games with scripted taps;
   - publishes it to the feed.

   If a deck has an error, the run fails and the log says which card. The contact sheets are in that run's **simulator-screenshots** artifact.
4. **Sync** from the phone.

CI also rebuilds every Monday morning, which picks up any picture whose source changed. To retire a deck, delete its folder in the repo, and remove it on the device from the app (**On the device** list).

### How much reading is there?

The six starter decks have about 245 screen pages, roughly 3–5 hours of reading, plus the games and oracles, which you can come back to again and again. Each new deck of 6–10 groups adds about 30–45 minutes. For "many hours a week", plan on 3–5 new decks a week, plus books in the Library.

## 6. When something goes wrong

| Symptom | |
|---|---|
| A card says "This card could not be shown" | A script error on that card. The message is on the card and in the log. The rest of the deck works. |
| An error page instead of a screen | Tap **Back**. Phone app → **Log** shows the traceback. |
| **Safe mode** screen | Read the reason. Try **Retry scripts**, then **Run factory scripts**. **Restore factory scripts** undoes every change in `sys/`. |
| Frozen, nothing responds | Press **Reset**. If it keeps happening, save a log from the flasher's monitor. |
| Want gen 1 back | Flash **inky gen 1** from the flasher. Your books stay on the SD card. Gen 1 ignores `/inky/`. |
| Want stock back | Flash your backup with **Local file at 0x0**. |

## Licences

- **Lua 5.4** (MIT).
- **Fonts:**
  - EB Garamond, IM Fell English, UnifrakturMaguntia, Cinzel, VT323: SIL Open Font License.
  - Special Elite: Apache 2.0.
  - DejaVu (UI and symbols): the Bitstream Vera / DejaVu free licence.
  - The TTFs are in `tools/fonts/`.
- **X4 Pro display setup:** from the FreeInk SDK (MIT).
- **Deck pictures:** public-domain works from Project Gutenberg and Wikimedia Commons. Each deck lists its sources in its cards.
- **Quoted texts:** public domain. Each is credited on its card.
