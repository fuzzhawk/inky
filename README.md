# inky

A late-night reading device built on the **Xteink X4 Pro** (ESP32-S3, 8 MB PSRAM, 4.3" e-paper with touch and front light). It shows **decks** (short chains of cards: text, poems, comics, engravings, oracles and small games paced for e-paper) and a **Library** of long reads. Everything on screen is a Lua script on the SD card, so the phone app or the web console that inky serves can change the UI and behaviour without reflashing. Since firmware 3 the firmware itself updates over Wi-Fi too, with automatic rollback.

> **Status:** v2 runs on the X4 Pro. v3 adds updates over Wi-Fi and the web console. CI tests v3 in the simulator, including installing and rolling back updates, but it hasn't been flashed to the device yet. Gen 1 (native C++ apps) is kept as a fallback image.

## Start here

| | |
|---|---|
| [docs/DEPLOY.md](docs/DEPLOY.md) | Flash, pair the phone, sync decks, add new content each week, recover. |
| [docs/DECK_FORMAT.md](docs/DECK_FORMAT.md) | How to write a deck. Paste it into Claude to have it write one. |
| [docs/UPDATES.md](docs/UPDATES.md) | Updates over Wi-Fi (system packages and firmware), the web console, trials and rollback. |
| [docs/PLATFORM.md](docs/PLATFORM.md) | How the platform fits together: SD layout, boot, refresh modes, stability, the phone API, the simulator. |
| [docs/LUA_API.md](docs/LUA_API.md) | Every Lua function, the shell libraries, and how to write a card type or a game. |
| [docs/LOGGING.md](docs/LOGGING.md) | Logs, crash reports, safe mode. |
| [docs/BRINGUP.md](docs/BRINGUP.md) | X4 Pro pin map and how it was found. |

## Starter decks

| Deck | Style | |
|---|---|---|
| **Mysteries & Signals** | terminal | The Buzzer, the Wow! signal, the Max Headroom intrusion, the Lincolnshire Poacher, the Taos Hum, Hessdalen lights, Tunguska, the Somerton Man. |
| **Night Stories** | gothic | Comics from public-domain sources: Dante with Doré's plates, Hearn's Yuki-Onna, the dancing plague of 1518, the green children of Woolpit, the Mary Celeste. |
| **Oracle & Rituals** | manuscript | I Ching, tarot, geomancy, sigils, lots, chaos-magic paradigms, small rites, a wanderer generator. |
| **Sound & Art Underground** | cabinet | Derbyshire, Oram, Schaeffer, Cage (with a working 4′33″), Moondog, Sun Ra, Partch, Nancarrow, industrial music, af Klint. |
| **Poems & Fragments** | classic | Whitman, Sappho, Heraclitus, Poe, Blake, Bashō, Dickinson, Shelley, Rossetti. |
| **Night Games** | plain | Codebreaker, Marienbad (nim), Lights Out, Fifteen, Field, riddles, Life, and *The Lantern House*, a branching story. |
| **Arcade** | plain | Twenty games and art toys built for one refresh a second, each its own deck on the Games shelf (the cyberdeck home lists them all under PROGRAMS). Physics: Long Shot, Orbit Garden, Sandglass, Keystone, Marble Plumber, Demolition Postcard. Turn-based action: Ink Ronin, Plague Lantern, Grapple Weasel, Harpoon, Rooftop Courier. Adventure: Ziggurat, Fog Walker, One Room Deep, Night Train, Cave Diver. Toys: Face in the Static, Moss, Ghost Ink, Pocket Creature (which lives on the sleep screen). |

## Layout

```
firmware/src/core   C++ core: Lua VM (memory cap, watchdog), logging + crash ring, layered VFS, safe mode, HTTP API,
                    updater (system packages, firmware OTA with trial and rollback), /rescue page
firmware/src/hal    esp32/ (X4 Pro: UC8279 panel, GT911 touch, buttons, SD, RTC, gauge, light) and sim/
firmware/lua/sys    the shell: boot, home, library, reader, deck viewer, settings, update, log; cards/, play/, lib/, fonts/
firmware/lua/web    the web console inky serves (status, updates, live screen, files, log, Lua, settings)
firmware/sim        headless simulator, scripted tours and play tests
decks/              deck sources (.deck.md), compiled by CI into the deck feed
tools/              deckc.py (decks), inkimg.py (dithering), mkfont.py (fonts), decktour.py (contact sheets),
                    mksyspkg.py + mkupdate.py (update packages and manifest)
android/            companion app: pairing, Wi-Fi, deck sync, books, file editor, log, screen, Lua console
flasher/            browser flasher (Web Serial): backup, flash, monitor, bring-up wizard
```

## CI

Every push builds:
- the 16 MB and 8 MB firmware, the gen-1 fallback and the probe;
- the Android APK;
- the decks;
- the over-the-air update files (app images, system package, manifest);
- a simulator run with screenshots of every deck page, the game play tests and the update tests.

Pushes to `main`, and a weekly Monday run, deploy the flasher and the deck feed to GitHub Pages: https://fuzzhawk.github.io/inky/

To run the simulator locally (needs cmake, g++, zlib, Python + Pillow):

```bash
python3 tools/deckc.py decks/*/*.deck.md --out /tmp/decks --index
```

```bash
DECKS=/tmp/decks firmware/sim/smoke.sh /tmp/sim-out
```
