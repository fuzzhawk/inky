# Logging, crash reports and safe mode

inky logs everything that could affect stability, from the first line of boot to the last step before a crash, and keeps it where you can read it: on the device, from the phone, over USB, and on the SD card.

## A log line

```
1234 2026-12-13 22:41:07 [5321.044] W deckview.lua: card oracle/c3 event failed: attempt to index a nil value
 │    │                   │         │ │              └ message
 │    │                   │         │ └ tag: the C++ module, or the Lua file that logged it
 │    │                   │         └ level: D debug · I info · W warn · E error · F fatal
 │    │                   └ seconds since boot
 │    └ wall-clock time (once the clock is set)
 └ sequence number (counts up from boot; use it to fetch only new lines)
```

## Where lines go

| Destination | What's kept | How to read it |
|---|---|---|
| **RAM ring** | The last ~96 KB of lines (about 1,000), in PSRAM. | On the device: home → **☰ log** (tap the top bar to filter by level). Phone app → **Log** tab (follows live every 3 s). `GET /api/log?since=SEQ&level=0..4&max=N`. Lua: `log.lines()`. |
| **SD card** | `/inky/logs/inky.log`, rotated to `inky.1.log`…`inky.3.log` at 256 KB, so about 1 MB of history. Info and up by default. Written every 5 s, and at once for warnings and errors. | Phone app → **Files** → `logs/`, or take the card out. |
| **USB serial** | Everything, live. | The flasher page → **Open monitor** → **Save log**. |
| **RTC crash ring** | The last 2 KB of lines, plus the last breadcrumb. Kept in memory that survives a panic or watchdog reset. | Reported at the next boot: as a log line, on the safe-mode screen, from `log.crash()`, and at `GET /api/crash` (phone app → **Log → Last crash**). |

## What gets logged

**The core:**
- **Boot:** build id, wake cause, reset reason, boot count, crash streak, and whether the SD card mounted (without one, it warns that nothing can be saved).
- **Display:** the time of each of the first 30 refreshes (debug level, `epd: partial refresh 410 ms …`), plus any refresh where the panel stayed busy for more than 5 s, and a `BUSY timeout` error if it never finishes.
- **Input:** touch-controller and I²C bus recovery (`touch: recovered …`, `I2C bus was stuck, recovered`).
- **Lua VM:** every caught error with its traceback, tagged with the script name; watchdog stops; out-of-memory; and the switch to safe mode with its reason.
- **Files and the phone API:** uploads, deletes and failed writes; pairing attempts, including wrong codes; reload and safe-mode requests.
- **Power:** the power button, sleep after the idle timeout, and going to sleep. The wake cause is in the next boot line.
- **Stability:** `stable: crash streak cleared` after 60 s of normal running.

**The shell (Lua):**
- Screens that fail (`app.lua`: "*screen* drawing failed: …", and the error page is shown).
- Cards that fail to draw, to handle an event or to tick, and unknown card types.
- Decks that can't be loaded, or that were skipped because their `deck.json` is broken.
- Fonts a script asked for that don't exist (warned once).
- A breadcrumb (`log.crumb`) every time a deck card is entered and every time a module is loaded, so a crash report says what was on screen.

**Your scripts:** `log.info(...)`, `log.warn(...)` and so on, tagged with the script's file name. `print(...)` logs at info.

## Breadcrumbs and crash reports

`log.crumb("deck oracle card c3")` stores a short "what is happening now" in RTC memory. It costs almost nothing and isn't written to the log itself. If the chip then panics, hits the hardware watchdog or browns out, the next boot logs:

```
E crash: previous run ended with panic while: deck oracle card c3 (crash streak 1)
```

followed by the crash ring's last lines. After 60 s of normal running, the crash streak resets to 0. **Three crashed boots in a row** start safe mode instead of the scripts.

## How errors are contained

| Failure | What happens |
|---|---|
| A card's `draw`, `event` or `tick` errors | That card shows "This card could not be shown" with the message. The deck keeps working, and the error is logged. |
| A screen's method errors | The screen is replaced by an error page with the message and a **Back** button. |
| A step runs longer than 4 s (endless loop) | The watchdog stops it with an error naming the script and line. |
| Lua runs out of memory (`lua_mem_kb`, default 4 MB) | The allocation fails with a catchable error, not a crash. |
| 5 script errors within 15 s, or `boot.lua` fails | Safe mode. |
| A native crash (panic, watchdog, brownout) | Reboot. The crash report is logged at the next boot. Three in a row → safe mode. |

## Safe mode

Safe mode is drawn by the C++ core with the built-in font, so it works even if every script on the card is broken. It shows the reason, the crash report if there is one, and the phone pairing code when Wi-Fi is on. Choose with **Prev/Next** and **Home**, or by tapping:

| Item | |
|---|---|
| **Retry scripts** | Start the Lua runtime again with the SD card's scripts. |
| **Run factory scripts** | Run only the built-in copy of `sys/`, ignoring your changes. Your decks and books still load. |
| **Restore factory scripts** | Delete everything under `sys/` on the card, then run. |
| **Wi-Fi: let the phone fix it** | Start the phone API so you can read the log and edit or delete the broken file from the phone app. |
| **Show log** | The last 400 lines, 30 per page. |
| **Restart device** | |

To enter safe mode on purpose, press **Reset** and then immediately press and hold **Previous page**. Holding Previous *before* Reset puts the chip into USB download mode instead, because Previous is the chip's boot pin. You can also enter it from the phone app (`POST /api/safe`) or from a script (`sys.safemode("why")`).

## Checking it works

The simulator's test tour deliberately triggers each case and checks the result: a card that errors, an endless loop, running out of memory, a broken `boot.lua`, too many errors, and recovery from safe mode. It's part of every CI run, and its screenshots are in the **simulator-screenshots** artifact.
