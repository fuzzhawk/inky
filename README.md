# inky

Custom firmware for the **Xteink X4 Pro** (ESP32-S3R8, 8 MB PSRAM, 4.3" e-ink with touch) plus an Android companion app. Everything runs on the device; the phone only loads files and settings over Wi-Fi.

> **Status:** the firmware runs in a desktop simulator, and the whole UI tour is scripted and screenshot-tested. **Nobody has built it for or flashed it to real hardware yet.** Pins, the panel's fast waveform and touch mapping are placeholders until bring-up (see [docs/BRINGUP.md](docs/BRINGUP.md)). The Android app has not been compiled yet.

![simulator screenshots](docs/sim-tour.png)

## Apps

| App | What it does |
|---|---|
| **Feed** | Endless world-news scroll: 16 RSS/Atom sources fetched on core 0, interleaved round-robin across sources, cached on SD (`feed/items.tsv`). The list is drag-scrolled from a 3-screen pre-rendered PSRAM strip, using fast-waveform frames while your finger moves and a clean refresh about 300 ms after you stop. Fling momentum is a few decelerating jumps. Wi-Fi is used in bursts. When fresh stories run out, older ones resurface. Tap a story for a readability-lite article view. |
| **Library / Reader** | EPUB (built-in zip + inflate), FB2, HTML, TXT/MD and **text PDFs** (on-device extraction from Flate content streams) reflow with serif 22/28 px fonts, a chapter list, saved position and progress. **Any PDF** (scanned, complex layout) is converted on the phone to `.ink` dithered page images. |
| **Mines** | Minesweeper-style logic game, with touch or buttons, chording and long-press to flag. |
| **Life** | Cellular automaton fidget / sleep toy; tap to seed it and change its speed. |
| **Lab** | Hardware push tests: refresh timing per mode, a 3D cube + particle physics fps test, a 17-level dithered gray ramp with ghosting checkerboard, touch sample rate, and an auto-scroll stress test. |
| **Video** | `.ivid` 1-bit XOR-delta video, paced to its fps, dropping frames the panel can't keep up with (stats overlay shows how many). |
| **Transfer** | HTTP API + mDNS (`_inky._tcp`). A 4-digit pairing code on the e-ink screen issues a token. Falls back to an `inky-setup` access point when no Wi-Fi is saved. |
| **Settings** | Front light (cubic curve on 14-bit PWM, to go below the stock minimum), warmth, dark mode, refresh policy, Wi-Fi burst, text size. |

## Layout

```
firmware/
  src/core      gfx (1-bit canvas, fonts), os (app stack, gestures, refresh/ghosting policy, settings, fs),
                ui widgets, inflate, zip, html/xml text, tiny HTTP server
  src/apps      launcher, feed, reader + books (formats), games, lab, video, transfer, settings
  src/hal       hal.h interface; esp32/ (X4 Pro: SSD1677-class EPD, GT911-style touch, ADC buttons, SD, Wi-Fi)
                and sim/ (virtual clock, scripted input, PNG screenshots, curl)
  sim/          headless simulator + smoke test
  platformio.ini
android/        Kotlin, zero dependencies: WebView UI (assets/index.html), NSD discovery, streaming upload,
                PdfRenderer -> .ink, MediaMetadataRetriever -> .ivid
tools/          mkfont.py (TTF -> bitmap font), mkvideo.py (ffmpeg -> .ivid), make_fixtures.py
docs/           BRINGUP.md, FORMATS.md
```

## Run the simulator

Needs cmake, g++, zlib, Python with Pillow, and ffmpeg.

```bash
firmware/sim/smoke.sh            # builds, makes an SD card of fixtures, runs sim/test/tour.txt -> firmware/sim/out/*.png
```

Script commands: `tap x y`, `hold x y`, `drag x0 y0 x1 y1 ms`, `btn up|down|left|right|ok|back|power`, `wait ms`, `realwait ms`, `open path`, `shot file.png`, `stats`. Refresh durations in the simulator are **modelled guesses** (Full 1600, Partial 420, Fast 130 ms). Real numbers come from **Lab → Refresh timing** on the device.

To exercise the phone API, run the sim with `INKY_HTTP_PORT=8765` and a script that opens Transfer and uses `realwait`; the pairing code is printed to stderr.

## Build for the device

```bash
cd firmware && pio run -e x4pro -t upload && pio device monitor
```

Do the bring-up checklist first. To revert, use the official Xteink web flasher.

## Android app

Open `android/` in Android Studio (AGP 8.5, minSdk 26) and run it. The device and phone must be on the same LAN; for first-time setup, join `inky-setup`.

## Not done yet
- A JS app runtime (Moddable or mquickjs). Apps are native C++ for now; the `os`/`Canvas` API was shaped so a binding layer can map onto it.
- Hyphenation, italics, images inside EPUBs, CJK fonts.
- A TLS certificate bundle (feeds currently use `setInsecure`).

## Browser flasher (no Python needed)

`flasher/` is a static page built with [esptool-js](https://github.com/espressif/esptool-js). CI bundles it with the firmware images and the APK.
It runs in Chrome or Edge via Web Serial. On macOS 10.15, use Chrome ≤ 128.

1. **Connect** reads the chip, PSRAM, MAC and flash size.
2. **Back up** downloads the full flash as a `.bin` file.
3. **Flash** writes inky (16 MB or 8 MB, picked by detected flash size), the **probe** firmware, or any local `.bin` at 0x0, e.g. your backup to restore stock.
4. **Monitor & probe** is a live serial dashboard:
   - GPIO levels and ADC voltages update as you press buttons.
   - An I²C scan over all pin pairs guesses chips by address (GT911 touch, PMIC, fuel gauge, …).
   - A PWM slider hunts for the front-light pins.
   - An SSD1677 fill test takes candidate display pins.

It is deployed to GitHub Pages from `main`. One-time setup: repo **Settings → Pages → Source: GitHub Actions**. Every run also uploads the site as the `flasher-site` artifact.
