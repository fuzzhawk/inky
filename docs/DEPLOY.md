# Deploying inky v3

Everything is built by GitHub Actions and served from **https://fuzzhawk.github.io/inky/**. You need Chrome on the Mac and the Android app, and nothing else.

> **Status:** v2 runs on the X4 Pro: flashing, the phone link over inky's own Wi-Fi, deck sync and the deck viewer have all been used on the device. v3 (updates over Wi-Fi, the web console) is tested in the simulator; its first USB flash is also its first run on the device. CI still tests every deck and game in the simulator before publishing.

## 1. Flash (once)

This is the last time inky needs the USB cable: from firmware 3 on, every update goes over Wi-Fi ([UPDATES.md](UPDATES.md)).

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

inky makes its own Wi-Fi network for the phone, **inky-setup**, so your home network isn't involved.

1. On inky, go to home → **☍ phone**. The page shows a 4-digit pairing code.
2. On the phone, join the Wi-Fi network **inky-setup**. Android will say it has no internet: choose to **stay connected**. Keep mobile data on if you can, because the app uses it to download decks while it talks to inky over Wi-Fi.
3. In the app, tap **inky's own Wi-Fi**, enter the code, and tap **Pair**. The app also sets inky's clock and time zone from the phone.

The pairing is remembered. Next time, open ☍ phone on inky, join inky-setup, and tap **inky's own Wi-Fi**.

**Home Wi-Fi is optional.** If you save your home network in the app (**Home Wi-Fi**), inky's Phone link page offers **Use … instead**. On home Wi-Fi, the page also has **Download decks here**, which downloads new decks straight from the feed with no phone involved. The same button switches back to **Use inky's own Wi-Fi**.

## 4. Get content on

- **Decks:** in the app's **Decks** tab, tap **Sync decks**:
  1. The app downloads new and changed decks from the feed onto the phone, over mobile data or any internet.
  2. It sends them to inky. Decks inky already has are skipped.

  **No mobile data?** Tap **Download only** while the phone has internet (at home, say). Later, on inky-setup, tap **Sync decks**: it sends what the phone already downloaded.
- **Books:** **Send a book** (EPUB, FB2, HTML, TXT, text PDF), or **Send a PDF as pages** for scanned or complex PDFs (rendered on the phone).
- **Scripts:** **Files** → edit or upload anything under `sys/` → **Save and reload**. See [PLATFORM.md](PLATFORM.md#changing-the-ui-without-reflashing).

If a sync stops, the reason stays under the buttons, and the same reason is written into inky's log (tag `phone`). Every request inky refuses is logged too (tag `api`).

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

The six starter decks have about 245 screen pages, roughly 3–5 hours of reading, plus the games and oracles. The long decks added since (mythology, the modern history decks, the occult figures) run from about 120 to over 400 cards each, 2–6 hours apiece. A 6–10 group deck adds 30–45 minutes.

## 6. When something goes wrong

| Symptom | |
|---|---|
| A card says "This card could not be shown" | A script error on that card. The message is on the card and in the log. The rest of the deck works. |
| An error page instead of a screen | Tap **Back**. Phone app → **Log** shows the traceback. |
| **Safe mode** screen | Read the reason. Try **Retry scripts**, then **Run factory scripts**. **Back to the factory system** undoes every change in `sys/` and stops using an installed system package. A browser at the address shown, `/rescue`, can install updates even then. |
| An update made things worse | It goes back by itself if it fails to start or errors. Otherwise: Settings → Software update → **Go back**, or the web console → Update → **Previous system** / **Previous firmware**. |
| Sync stops | The reason is shown under the Sync button and in inky's log. "No internet": turn on mobile data, or use **Download only** at home first. "network error" sending to inky: check the phone is still on inky-setup (Android sometimes switches back to a network with internet). |
| Frozen, nothing responds | Press **Reset**. If it keeps happening, save a log from the flasher's monitor. |
| Want gen 1 back | Flash **inky gen 1** from the flasher. Your books stay on the SD card. Gen 1 ignores `/inky/`. |
| Want stock back | Flash your backup with **Local file at 0x0**. |

## 7. Updates

Settings → **Software update** checks for updates on your home Wi-Fi and installs them. Or use the web console (`http://192.168.4.1/` on inky's own Wi-Fi → **Update**) or the phone app (**Tools** → **Updates**). Details are in [UPDATES.md](UPDATES.md).

## Licences

- **Lua 5.4** (MIT).
- **Fonts:**
  - EB Garamond, IM Fell English, UnifrakturMaguntia, Cinzel, VT323: SIL Open Font License.
  - Special Elite: Apache 2.0.
  - DejaVu (UI and symbols): the Bitstream Vera / DejaVu free licence.
  - The TTFs are in `tools/fonts/`.
- **X4 Pro display setup:** from the FreeInk SDK (MIT).
- **Deck pictures:** public-domain works from Project Gutenberg, Wikimedia Commons and museum open-access collections, plus a few freely licensed (CC BY / CC BY-SA) photographs, each credited with its author and licence in its caption or in its group's source line.
- **Quoted texts:** public domain. Each is credited on its card.
