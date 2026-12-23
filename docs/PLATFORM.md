# inky platform (v3)

inky is a thin, stable C++ core with everything you see written in Lua. The core runs the display, touch, buttons, SD card, Wi-Fi, logging, crash recovery and the updater. The home page, library, deck viewer, settings, every card type, and the web console are files on the SD card or in an installed system package, so you can change the UI and how it behaves without reflashing. Since v3 the firmware itself updates over Wi-Fi too ([UPDATES.md](UPDATES.md)), so the USB cable is only needed for the very first install.

```
┌──── Lua + web console (SD override → installed system package → copy built into the firmware) ──────┐
│  boot.lua → app (screen stack) → home · library · reader · deckview · settings · log · phone       │
│  cards/<type>.lua  (title text quote poem image list reveal choice comic oracle script)             │
│  play/<name>.lua   (games and toys used by script cards)       lib/ (ui, art, decks, cards)         │
│  web/  (the web console: index.html, console.js)       lib/routes.lua (/x/… routes written in Lua)  │
├───────────────────────────── Lua API: gfx screen fs json log sys net book ──────────────────────────┤
│  C++ core: VM with memory cap and watchdog · safe mode · logging + crash ring · layered VFS ·        │
│            HTTP server (API, console, /rescue) · updater (system packages, firmware OTA, rollback)   │
│  HAL: UC8279 e-paper · GT911 touch + Home key · buttons · SD (SDMMC) · battery · RTC · front light   │
└──────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Related docs:
- [LUA_API.md](LUA_API.md): every function a script can call, and how to write a screen, card type or game.
- [DECK_FORMAT.md](DECK_FORMAT.md): writing decks (paste it into Claude to have it write one).
- [LOGGING.md](LOGGING.md): logs, crash reports and safe mode.
- [DEPLOY.md](DEPLOY.md): flashing, first boot, and getting content onto the device.
- [UPDATES.md](UPDATES.md): updating the system and the firmware over Wi-Fi, trials and rollback.
- [BRINGUP.md](BRINGUP.md): the X4 Pro pin map and how it was found.

## The SD card

Everything lives in one folder, `/inky`, on the card. Scripts only see paths inside it.

| Path | What | Who writes it |
|---|---|---|
| `sys/` | The shell: `boot.lua`, screens, `lib/`, `cards/`, `play/`, `fonts/`, `data/`. **Empty by default**: every file falls back to the copy built into the firmware. Put a file here to replace the built-in one. | You, from the phone app's **Files** tab |
| `decks/<id>/` | One deck: `deck.json` plus `img/*.ib` pictures and any deck-specific scripts. | The phone app (**Sync decks**) |
| `books/` | Long reads: EPUB, FB2, HTML, TXT/MD, text PDFs, and `<name>/` folders of pre-rendered pages from the phone. | The phone app (**Send a book**) |
| `web/` | Overrides for the web console's files, same rule as `sys/`. **Empty by default.** | You, from the web console's **Files** editor |
| `system/` | Installed system packages (`<id>/sys/`, `<id>/web/`, `manifest.json`) and `state.json` (active, previous, trial). | The updater ([UPDATES.md](UPDATES.md)) |
| `update/`, `backup/` | Downloads in progress; overrides moved aside when a system package was installed. | The updater |
| `state/` | Reading progress, card state (game positions, oracle draws), book positions. Safe to delete. | The shell |
| `logs/` | `inky.log` and its rotated copies. | The core |
| `settings.json` | Settings (`light`, `warmth`, `sleep_min`, `full_every`, `gray`, `lua_mem_kb`, `wifi_mode`, `tz_min`, `feed_url`, Wi-Fi, pairing token). | The core |

The firmware also contains a **factory copy** of `sys/`, `web/` and the built-in test deck. A file under `sys/` or `web/` comes from the first of three layers that has it: an **override** on the card (`/inky/sys/…`), the **installed system package** (`/inky/system/<id>/sys/…`), and the **factory copy**. If the card is missing or empty, inky still boots from the factory copy. `fs.list` and `/api/files` report each entry's layer.

## Boot, steps and sleep

1. The core starts logging (to serial and RAM), mounts the SD card, and reads the crash report left by the previous run, if any.
2. It runs `sys/boot.lua`, which defines `inky_step(events, now)` and pushes the home screen.
3. The main loop turns touch and buttons into events (`tap`, `longpress`, `drag…`, `swipe`, `button`, `repeat`, `power`, `wake`) and calls `inky_step` with them. The return value is how many ms until the script wants to run again (`nil` means "only when there is input"), so the CPU sleeps between steps.
4. The script draws into the screen canvas and calls `screen.show(mode)` to push it to the panel.
5. **Power**, or `sleep_min` minutes with no input, calls `inky_sleep()` to draw the sleep screen, then deep-sleeps. Power wakes it, and the shell receives a `wake` event.

### Refresh modes

| Mode | Time (approx.) | Use |
|---|---|---|
| `partial` | ~0.4 s | Normal page changes. No flash. |
| `fast` | shorter than partial | Game moves, animation frames. Leaves more ghosting. |
| `full` | ~1.5 s | Flashes black and white and clears ghosting. Used on entering a deck, and every `full_every` pages. |
| `gray` | ~1.5 s | 4-level gray pictures. The next refresh is forced to `full`. |
| `auto` | | `partial`, or `full` once `full_every` partials have built up. |

These timings are estimates. Measured numbers will come from the device's log (`epd: push`).

## Stability

The device is meant to run unattended for weeks, so a bad script can never brick it:

- **Memory cap:** Lua gets at most `lua_mem_kb` (default 4096 KB) of the 8 MB PSRAM. Past that, allocations fail with a catchable error, not a crash. Off-screen canvases are capped at 3 MB in total.
- **Watchdog:** a single step may run for 4 s of Lua time (time spent waiting on the panel, SD card or network doesn't count). A step that runs longer is stopped with an error. `sys.budget(ms)` raises the limit for one step.
- **Errors contained at three levels:**
  - A card that fails shows "This card could not be shown" with the error.
  - A screen that fails is replaced by an error page.
  - The core catches anything else and passes it to `inky_error`.
- **Safe mode:** the core takes over with a native menu, using only the built-in font, after:
  - 5 script errors within 15 s;
  - `boot.lua` failing;
  - 3 crashes in a row (panic or hardware watchdog);
  - holding **Previous page** while starting up: press Reset, then press and hold Previous straight away. Previous is also the chip's boot pin, so holding it *before* pressing Reset puts the chip into USB download mode instead;
  - the phone asking for it.

  The menu offers:
  - **Retry scripts**
  - **Run factory scripts** (ignores everything in `sys/` on the card)
  - **Restore factory scripts** (deletes `sys/` overrides)
  - **Wi-Fi: let the phone fix it** (starts the phone API)
  - **Show log**
  - **Restart device**
- **Crash ring:** the last log lines and a "what was running" breadcrumb survive a crash in RTC memory. They're logged and shown at the next boot, and served at `/api/crash`.
- **Atomic writes:** `fs.write` writes a temporary file and renames it, so a power cut never leaves a half-written `deck.json` or settings file.
- **Sandbox:** scripts get no `io`, `os`, `debug` or `package`, and no bytecode loading. `require` and `dofile` read only from `/inky`, and paths with `..` are refused.

## Phone API

The phone app talks to the device over HTTP on port 80, advertised as `_inky._tcp` over mDNS. By default (`wifi_mode` = `own`), the device creates its own open network, **inky-setup**, at `192.168.4.1`, and the app sends its device traffic over that Wi-Fi while downloading decks over mobile data. With `wifi_mode` = `home`, it joins the saved home network instead, falling back to its own network if it can't.

Pairing: the device shows a 4-digit code, and the phone sends it as the body of `POST /api/pair`, which returns a token. After 5 wrong codes, pairing is switched off until the Phone link page is opened again. Every other call needs that token in the `x-inky-token` header.

| Endpoint | |
|---|---|
| `GET /api/info` | Version, build, API level, board, system version, battery, memory, SD, uptime (no token needed). |
| `GET /api/files?path=` · `GET/PUT/DELETE /api/file?path=` · `POST /api/mkdir?path=` | Files under `/inky`. `DELETE …&tree=1` removes a folder. |
| `GET /api/log?since=&level=&max=` · `GET /api/crash` | Log lines and the last crash report. |
| `POST /api/eval` | Runs a Lua chunk on the device (body = code). Returns what it printed and its results, or the error. |
| `POST /api/reload` | Restarts the Lua runtime, picking up changed scripts without a reboot. |
| `POST /api/safe` · `POST /api/factory-restore` | Enter safe mode · delete the `sys/` and `web/` overrides and reload. |
| `GET /api/update` · `POST /api/update/system` · `/firmware` · `/rollback` · `/overrides` · `/restart` | Updates over Wi-Fi: [UPDATES.md](UPDATES.md#api). |
| `/x/…` | Routes written in Lua (`sys/lib/routes.lua`); see [LUA_API.md](LUA_API.md#routes-web-pages-in-lua). |
| `GET /` (anything outside `/api/` and `/x/`) · `GET /rescue` | The web console (files under `web/`, no token for the page itself) · the rescue page built into the firmware. |
| `GET /api/screen` | The current screen as a BMP image. |
| `POST /api/input?type=&x=&y=&name=` | Inject a tap or button press (remote control). |
| `GET/POST /api/settings` · `POST /api/wifi` | Settings and Wi-Fi credentials. The token and password are never returned. |
| `POST /api/time` | Body `<unix seconds> <minutes east of UTC>`: sets the clock (system and RTC chip) and the time zone (`tz_min`). |
| `POST /api/note?level=info\|warn\|error` | Body = text: writes a line tagged `phone` into the device log (the app reports its sync steps and failures this way). |

The phone app's **Files**, **Log**, **Screen**, **Lua console** and **Updates** cards, and the web console that inky serves at `http://<inky>/`, are thin front ends for these endpoints. The web console has pages for status, updates, a live screen you can tap, files (with an editor), the log, a Lua console, and settings. Every request is logged at debug level, and every refused or failed one as a warning with its status and reason.

On home Wi-Fi, the device can also fetch decks itself: Phone link → **Download decks here** (`sys/sync.lua`) reads the feed at `feed_url` and downloads new and changed decks one file per step, writing each deck's `deck.json` last.

## Changing the UI without reflashing

**Home skins.** `sys/home.lua` picks the home screen from the `skin` setting (Settings → **Home style**): `cyber`, the default (`home_cyber.lua`: a cyberdeck console with status bars, numbered panels, and every Games-shelf deck one tap away under PROGRAMS), or `classic` (`home_classic.lua`: the manuscript title page). The deck browser follows the same choice. A new skin is a file `sys/home_<name>.lua` that returns `{new = ...}` like those two. Set `skin` to its name (in the web console's Settings, or `sys.set("skin", "name")` in the Lua console) and reload. A skin that fails to load falls back to classic, and the log says why.

For a whole new system (or new firmware), install an update: [UPDATES.md](UPDATES.md). For one file:

1. Phone app → **Files** (or the web console → **Files**) → open `sys/home.lua` (or any other file). It loads the installed or built-in copy if the card has none.
2. Edit it and tap **Save and reload**. The file is written to the card, so it now replaces the built-in copy, and the runtime restarts in about a second.
3. If it breaks, the error shows on the device and in **Log**. Fix it, or open **Files** and delete your copy to go back to the built-in one. If the device ends up in safe mode, choose **Back to the factory system** (deletes the overrides and stops using any installed package).

New card types go in `sys/cards/<type>.lua`, and new games or toys in `sys/play/<name>.lua` or inside a deck's folder. A deck can bring its own scripts with it (`src: myscript.lua` resolves to the deck folder first).

## Simulator

`firmware/sim/` builds the same core and Lua against a virtual panel and input, and saves screenshots. Building it needs cmake, g++, zlib and Python with Pillow. In CI it:

1. tours every card of the built-in test deck, including fault injection (a crashing card, an endless loop, out of memory, a broken `boot.lua`) and checking that safe mode is entered and left;
2. compiles every deck in `decks/` and screenshots every page into contact sheets;
3. plays the games and branching cards with scripted taps and checks their state with `expect`.

The screenshots are in the **simulator-screenshots** artifact of each CI run.

```bash
python3 tools/deckc.py decks/*/*.deck.md --out /tmp/decks --index
DECKS=/tmp/decks firmware/sim/smoke.sh /tmp/sim-out
```

Script commands:
- input: `tap x y`, `hold x y`, `drag x0 y0 x1 y1 ms`, `btn prev|next|home|power`;
- timing: `wait ms`, `realwait ms`;
- capture: `shot file.png`, `stats`, `log`;
- Lua: `eval LUA`, `reload`;
- checks: `expect LUA-EXPR` (passes on `true` or `"ok"`), `expect-no-errors`, `expect-safe-mode`, `expect-running`.

The simulator exits with code 2 if any check fails.
