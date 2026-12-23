# Updates over Wi-Fi

From firmware 3 on, inky never needs the USB cable again. Everything installs over Wi-Fi: the UI and behaviour (the Lua system), the web console, and the native firmware itself. Every install starts **on trial**, and if it fails, inky goes back to what it had by itself.

```
┌──────────────────────────── what you can replace, and how ────────────────────────────┐
│  one file          sys/… or web/… on the card     Files tab, web console, /api/file      │
│  the whole system  inky-system-rN.zip             Software update, web console, phone app │
│  the firmware      inky-app-<board>.bin           Software update, web console, phone app │
│  everything        inky-x4pro-16mb.bin over USB   the flasher page (first install only)  │
└──────────────────────────────────────────────────────────────────────────────────────────┘
```

## Three ways to install

| Where | How | Needs |
|---|---|---|
| **On inky** | Settings → **Software update** → **Check for updates** → **Install**. | inky on your home Wi-Fi with internet (Settings → Phone link → use your network). |
| **Web console** | Join inky's Wi-Fi (or the same home network), open `http://192.168.4.1/` (or the address on the Phone link page) in any browser → **Update**. Either choose a file you downloaded, or **Check online** if the computer also has internet. | A browser. |
| **Phone app** | **Tools** → **Updates** → **Check for updates**. The phone downloads over mobile data while it stays on inky's Wi-Fi, then sends the file to inky. **Install a file…** sends one you downloaded. | The companion app. |

`http://<inky>/rescue` is a small page built into the firmware. It can pair, install either kind of update, go back, and restart, even when the system package (and the web console in it) is broken. Safe mode shows its address.

The update files are published with every CI build at https://fuzzhawk.github.io/inky/update/ (`manifest.json` lists them). The flasher page links them too.

## What gets installed

### System packages

`inky-system-rN.zip` holds the whole Lua system, `sys/` (the shell, screens, card types, games, fonts and data), and the web console, `web/`. Its `manifest.json`:

```json
{"name": "inky-system", "version": "3.0.0", "build": "abc1234", "seq": 412, "api": 3,
 "created": "2026-12-23T10:00:00Z", "files": {"sys/boot.lua": "<sha256>", "...": "..."}}
```

- **seq** orders builds (the CI run number). A package installs only if it is newer than the system built into the running firmware, and the firmware's own system is the floor: once you install firmware r420, an installed package r415 is set aside without being deleted.
- **api** is the native API level the scripts need. Firmware with a lower `INKY_API` refuses the package and says to update the firmware first.
- **files** are checked: a file whose SHA-256 doesn't match, or a missing one, refuses the whole package. An upload can also carry `?sha256=` for the zip itself.

inky unpacks it into `/inky/system/<id>/` (for example `s412-abc1234`). It keeps the previous package and removes older ones.

Files under `sys/` and `web/` are looked up in three layers. The first layer that has the file wins:

1. **Override:** `/inky/sys/…`, `/inky/web/…`. Single files you push while developing (Files tab, web console editor).
2. **Package:** `/inky/system/<id>/sys/…`, the installed system.
3. **Factory:** the copy built into the firmware.

Installing a package **moves existing overrides aside** into `/inky/backup/overrides-<time>/`, so the new system runs as built. Tick **keep single-file overrides** (`?keep_overrides=1`) to leave them. The web console's **Move overrides aside**, and Software update on inky, do the same at any time.

### Firmware

`inky-app-<board>.bin` is the app image from the build (`firmware/.pio/build/<env>/firmware.bin`). A whole merged image (`inky-x4pro-16mb.bin`, the one the flasher writes at 0x0) works too: inky installs only its app part.

The image is written into the **spare app slot** (the 16 MB partition table has two 6.25 MB slots; the firmware is about 2.5 MB). Before inky switches to it, it checks:
- that it is an ESP32 app image, and that ESP-IDF's image checksum is good;
- that it carries the inky marker (`INKY-FW1;variant=<board>;api=N;`), so another project's firmware or the stock Xteink firmware is refused (those go on over USB);
- that it is for this board (`x4pro` or `x4pro_8mb`);
- the SHA-256, when one is given.

Then inky restarts into it.

### Which one does inky need?

CI fingerprints the native sources (`firmware/src`, `firmware/lib`, `platformio.ini`) as `native`. The firmware knows its own fingerprint, and the update manifest has the latest one:

- **Fingerprints differ:** install the **firmware**. It carries the matching system, so nothing else is needed.
- **Fingerprints match:** only Lua, fonts, data or the console changed. Install just the **system package** (about 300 KB): no firmware flash.

The manifest (`update/manifest.json`):

```json
{"name": "inky-update", "seq": 412, "build": "abc1234", "native": "9f1c2e7a0b44", "version": "3.0.0", "api": 3,
 "date": "2026-12-23", "notes": "commit subject",
 "system": {"file": "inky-system-r412.zip", "size": 296000, "sha256": "…"},
 "firmware": {"x4pro": {"file": "inky-app-x4pro.bin", "size": 2450000, "sha256": "…"},
              "x4pro_8mb": {"file": "inky-app-x4pro_8mb.bin", "size": 2450000, "sha256": "…"}}}
```

`sys/update.lua` (`M.plan`), the web console and the phone app all decide with the same rule. To point inky at another manifest, set the `update_url` setting.

## Trials and automatic rollback

**System:** a new package runs on trial until the scripts have run for a healthy minute (no safe mode, screen drawn). inky goes back to the previous package, or to the firmware's own system if there is none, if any of these happens:
- `boot.lua` fails to start;
- the scripts hit 5 errors in 15 s (the safe-mode trigger);
- the trial isn't confirmed within 3 starts.

The log says why, and so do Software update, the web console and `GET /api/update` (`note`).

**Firmware:** a new image runs on trial, counted in NVS. Every start that doesn't reach a minute of running with something on the screen counts as a failure (waking from sleep doesn't count). After 3 failures, inky switches back to the previous slot and says so in the log. A minute of the main loop is enough to confirm it, even in safe mode, because then the device can still be reached and updated again.

What a trial can't catch: firmware that dies before `setup()` runs at all (for example, a broken static initialiser), and firmware whose Wi-Fi or web server is broken but which still runs. For those, use the flasher page over USB once more. Your SD card is untouched either way.

**By hand:**

| | On inky | Web console / app | API |
|---|---|---|---|
| Previous system | Software update → Go back | Previous system | `POST /api/update/rollback?what=system` |
| Firmware's own system | Software update → Go back (no previous) · safe mode → **Back to the factory system** | Firmware's own system | `…?what=factory` |
| Previous firmware | (none) | Previous firmware | `…?what=firmware` (restarts) |

## API

All endpoints need the pairing token (`x-inky-token` header or `?token=`), like the rest of the phone API ([PLATFORM.md](PLATFORM.md#phone-api)).

| Endpoint | |
|---|---|
| `GET /api/update` | `{api, firmware: {version, build, seq, variant, native, running, spare, spare_kb, spare_valid, trial_boots, note}, system: {id, version, build, seq, api, source}, factory: {…}, trial, tries, active, previous, overrides, factory_only, note, packages: [{id, version, seq, usable, why}]}` |
| `POST /api/update/system[?sha256=&keep_overrides=1]` | Body = the zip. Unpacks, checks, installs, reloads the scripts. `{ok, id, version}` or `{error}` (400). |
| `POST /api/update/firmware[?sha256=&force=1]` | Body = the image. Streams it into the spare slot, checks it, restarts about 1.5 s after answering. `{ok, restart, variant, api, sha256}` or `{error}`. `force=1` skips the board check. |
| `POST /api/update/rollback?what=system\|factory\|firmware` | See above. |
| `POST /api/update/overrides` | Moves `sys/` and `web/` overrides into `backup/`. |
| `POST /api/update/restart` | Restarts inky. |
| `GET /` and other paths outside `/api/` and `/x/` | The web console, from `web/`. No token needed for the page itself. |
| `GET /rescue` | The built-in rescue page. |
| `/x/…` | Routes written in Lua ([LUA_API.md](LUA_API.md#routes-web-pages-in-lua)). |

From Lua: `sys.update()`, `sys.install(zip)`, `sys.flash(bin, sha256)`, `sys.rollback(what)`, `net.fetch(url, path, sha256)`, `net.job(id)`.

## Publishing an update

Push to `main`. CI then:
1. builds the firmware with `INKY_SEQ` (the run number), `INKY_BUILD` (the short commit) and `INKY_NATIVE`;
2. copies the two app images to `inky-app-x4pro.bin` and `inky-app-x4pro_8mb.bin`;
3. builds the system package with `tools/mksyspkg.py`, and the manifest with `tools/mkupdate.py`;
4. publishes all of it under `update/` on the Pages site, with the flasher and the deck feed.

By hand:

```bash
python3 tools/mksyspkg.py firmware/lua /tmp/upd/inky-system-r900.zip --seq 900 --build mine
```

```bash
curl -H "x-inky-token: $TOKEN" --data-binary @/tmp/upd/inky-system-r900.zip http://192.168.4.1/api/update/system
```

A local build has `seq` 0 and fingerprint `local`, so any published package is newer than its own system.

## Raising the API level

`INKY_API` (in `firmware/src/core/version.h`) is the contract between the firmware and the system packages. When `api.cpp` gains a function that the shipped Lua relies on, raise it. That way, a new system package isn't installed onto older firmware that lacks the function: the device updates its firmware first, because the native fingerprint changed too. Never remove or change a function that an earlier level had, or older packages break on newer firmware. Scripts can check `sys.api()`.

## Testing

`firmware/sim/test/update.sh` runs in CI as part of `smoke.sh`. In the simulator, it:
- installs packages (good, older, damaged, wrong checksum);
- runs a package on trial and confirms it;
- rolls a broken package back by itself;
- checks overrides and moving them aside;
- serves the web console and `/rescue`;
- answers Lua routes, and checks `gfx.save`, `fs.sha256` and `fs.unzip`;
- refuses random data, foreign firmware and the wrong board, and accepts a merged image;
- restarts into new firmware, confirms its trial, and undoes a firmware that never confirms after 3 starts;
- runs inky's own Software update against a manifest on a local web server.

The simulated firmware slot is a file beside the SD folder (`sim-ota/`).
