# inky Lua API

Scripts are Lua 5.4. The standard `string`, `table`, `math`, `utf8` and `coroutine` libraries are available. `io`, `os`, `debug` and `package` are not. `require("name")` and `dofile(path)` load text files from the SD card's `/inky` folder (with the built-in factory copy as fallback), and `require` looks in `/`, `sys/lib/` and `sys/`. `print(...)` writes to the log, and tables print as JSON.

Paths are always relative to `/inky`, for example `decks/oracle/deck.json`. Absolute paths and `..` are refused.

How the pieces fit together is in [PLATFORM.md](PLATFORM.md).

## Entry points (sys/boot.lua)

The core calls these global functions:

| Function | When |
|---|---|
| `inky_step(events, now) -> ms or nil` | On input, or once the time the last call returned has passed. `events` is a list (see below). Return ms until you want to run again, or `nil` to run only on input. |
| `inky_sleep()` | Just before deep sleep: draw the sleep screen. The core does a full refresh after it. |
| `inky_error(msg)` | After the core caught an error from your code. |
| `inky_http(req) -> body, [status], [type]` | A web request for `/x/…` (see [routes](#routes-web-pages-in-lua)). |

Each call is one *step*. A step may run for 4 s of Lua time, not counting native calls such as screen refreshes, file reads and HTTP. Past that, the watchdog stops it with an error. Split long work across steps, or call `sys.budget(ms)` first.

### Events

`{type=, x=, y=, dx=, dy=, vx=, vy=, name=}`

| type | fields |
|---|---|
| `tap`, `longpress` (held 600 ms) | `x`, `y` |
| `dragstart`, `drag`, `dragend` | `x`, `y`, `dx`, `dy` (from the start), `vx`, `vy` (dragend) |
| `swipe` | `name` = `left` · `right` · `up` · `down` |
| `button`, `buttonup` | `name` = `prev` · `next` · `home` (the touch key) |
| `repeat` | `name` = `prev` · `next`, every 180 ms while held |
| `power` | The power button. The shell puts the device to sleep. |
| `wake` | First step after waking from sleep. |

The screen is 480 × 800, portrait. `gfx.W`, `gfx.H`.

## gfx: drawing

`gfx.save(path, [bpp=1], [x, y, w, h])` saves the current target (the screen, or a canvas) as an `.ib` image: 1, 2 or 8 bits per pixel. It is useful for screenshots, and for caching something expensive to draw.


Everything draws into the current target: the screen, or a canvas set with `gfx.target(c)`. Colours are `0..255` or `"black" | "dark" | "light" | "white"` (also `gfx.BLACK`, `DARK` = 85, `LIGHT` = 170, `WHITE`). The panel is 1-bit for `partial`/`fast` refreshes, so grays are dithered when shown, and drawn as real gray only by a `gray` refresh.

| Function | |
|---|---|
| `gfx.size() -> w, h` | Of the current target. |
| `gfx.clear([col=white])` | |
| `gfx.fill(x, y, w, h, [col])` · `gfx.rect(x, y, w, h, [col], [thick=1])` | |
| `gfx.rrect(x, y, w, h, r, [col], [filled], [thick])` | Rounded rectangle. |
| `gfx.line(x0, y0, x1, y1, [col], [thick])` | |
| `gfx.circle(cx, cy, r, [col], [filled], [thick])` · `gfx.ellipse(cx, cy, rx, ry, [col], [filled])` | |
| `gfx.poly({x1,y1,x2,y2,...}, [col], [filled], [thick])` | |
| `gfx.pixel(x, y, [col])` · `gfx.get(x, y) -> col` | |
| `gfx.pattern(x, y, w, h, level, [style])` | Fill with a texture of density `level` 0..16: `style` = `"hatch"`, `"cross"`, `"dots"`, or (default) ordered dither. |
| `gfx.invert(x, y, w, h)` · `gfx.dither([x, y, w, h])` | Invert an area; dither gray pixels to black and white. |
| `gfx.clip(x, y, w, h)` · `gfx.clip()` | Set or clear the clip rectangle. |
| `gfx.text(s, x, y, [style]) -> w, h` | Draw UTF-8 text. `style` is a font name, or `{font=, color=, align="left"\|"center"\|"right", width=, gap=, lines=, bold=, underline=}`. With `width`, text wraps (and `align` is within that width). `lines` truncates with "…". |
| `gfx.measure(s, [style]) -> w, h` | The size `gfx.text` would draw. |
| `gfx.wrap(s, font, width) -> {lines}` | |
| `gfx.font(name) -> lineHeight, ascent, descent` | `nil` if there's no such font. |
| `gfx.image(path, x, y, [opt]) -> w, h, x, y` | Draw an `.ib` image (1, 2 or 8 bits per pixel, made by `tools/deckc.py` / `inkimg.py` or the phone app). Loaded images are cached. `opt = {w=, h=, fit="contain"\|"cover"\|"stretch", invert=, key=}`. `key` = a colour to treat as transparent. Returns the drawn size and position. |
| `gfx.imageinfo(path) -> w, h, bpp` or `nil, err` | |
| `gfx.canvas(w, h, [col]) -> canvas` | Off-screen canvas (8-bit gray, at most 3 MB for all canvases together). `c:size()`, `c:free()`. Freed by the garbage collector too. |
| `gfx.target(canvas)` · `gfx.target()` | Draw into a canvas, or back to the screen. |
| `gfx.blit(canvas, x, y, [opt])` | Copy a canvas onto the target. `opt = {w=, h=}` scales; `{sx=, sy=, sw=, sh=}` crops; `key=` transparent colour. |

**Fonts:**
- **Text:** `body`, `body_b`, `body_i`, `body_lg` (serif); `garamond_title`; `fell`, `fell_i`, `fell_sc`, `fell_title` (IM Fell); `fraktur`, `fraktur_title`; `cinzel`, `cinzel_title`; `type`, `type_lg` (typewriter); `term`, `term_lg`, `mono`; `ui`, `ui_bold`, `title`, `small`.
- **Symbols:** `symbols`, `symbols_sm`, `symbols_lg`: planets, signs, alchemy, I Ching, dice, cards, arrows, ornaments.

Fonts are `.ifnt` files in `sys/fonts/` and can be replaced or added there (`tools/mkfont.py`). A missing glyph falls back to the base letter for accented Latin, then to `?`.

## screen

| Function | |
|---|---|
| `screen.show([mode="auto"]) -> ms` | Push the screen canvas to the panel. `mode`: `auto`, `partial`, `fast`, `full`, `gray`. Returns how long the panel took. Not allowed while a canvas is the target. |
| `screen.stats() -> {last_ms, full, partial, fast, gray, since_full, gray_ok}` | Refresh counts since boot. |

The shell (`app.lua`) calls `screen.show` for you after drawing, so screens and cards only ask for a mode through `app.redraw(mode)` or `ctx.redraw(mode)`.

## fs: files

| Function | |
|---|---|
| `fs.read(path, [max]) -> string` or `nil, err` | |
| `fs.write(path, data) -> ok` | Atomic. Creates parent folders. |
| `fs.append(path, data) -> ok` | |
| `fs.list([dir]) -> {{name=, dir=, size=, factory=, layer=}, ...}` | Under `sys/` and `web/`: overrides (`layer=0`), then the installed system package (`1`), then the built-in copy (`2`, `factory=true`). |
| `fs.exists(p)` · `fs.isdir(p)` · `fs.size(p)` · `fs.onsd(p)` | `onsd` is false for a file that exists only as the factory copy. |
| `fs.sha256(p) -> hex` or `nil` | SHA-256 of a file. |
| `fs.unzip(zip, dir) -> count` or `nil, err` | Unpack a zip on the card into `dir`. |
| `fs.remove(p, [tree])` · `fs.mkdir(p)` · `fs.rename(a, b)` | `tree = true` removes a folder and everything in it. |

## json

`json.decode(s)` → a value (errors on bad JSON). `json.encode(v)` → a string.

## log

| Function | |
|---|---|
| `log.debug(...)` · `log.info(...)` · `log.warn(...)` · `log.error(...)` | Arguments are joined with spaces. The tag is the calling script's file name. |
| `log.crumb(text)` | A breadcrumb: "what is happening now". Kept in RTC memory and reported if the device crashes. The deck viewer sets one per card. |
| `log.lines([since_seq], [min_level 0..4], [max=200])` | `{{seq, ms, level="I", lv, tag, msg, text}, ...}` |
| `log.counts() -> {debug, info, warn, error, fatal, last}` | |
| `log.crash() -> text` or `nil` | The crash report from this boot. |

Details are in [LOGGING.md](LOGGING.md).

## sys

| Function | |
|---|---|
| `sys.millis()` | Ms since boot. |
| `sys.time()` | Unix time, from the RTC chip, set from the network when online. |
| `sys.date([fmt], [t])` | A table `{year, month, day, hour, min, sec, wday, yday, valid}`, or a `strftime` string if `fmt` is given. `valid` is false until the clock has been set. |
| `sys.battery() -> percent, charging` | |
| `sys.light([level 0..100], [warmth 0..100]) -> level, warmth` | Set or read the front light (also saved as settings). |
| `sys.get(key, [default])` · `sys.set(key, value)` | Settings. The default's type picks how the stored text is returned (number, boolean, string). `sys.set(key, nil)` deletes. `api_token` and `wifi_pass` are private. |
| `sys.sleep()` | Sleep screen, then deep sleep, after this step. |
| `sys.reload()` | Restart the Lua runtime after this step (picks up changed scripts). |
| `sys.restart()` | Reboot the chip. |
| `sys.safemode([reason])` | Stop scripts and show the safe-mode menu. |
| `sys.mem() -> used, peak, limit` | Lua memory in bytes. |
| `sys.budget(ms)` | Raise the watchdog limit for the current step. |
| `sys.idle()` | Ms since the last input. |
| `sys.version() -> version, build` | |
| `sys.stats()` | `{uptime, heap, psram, script_errors, image_cache, canvas_bytes, sd, factory_only, reset, boots}` |
| `sys.fault([msg])` | Raise an error on purpose (for testing error handling). |
| `sys.api() -> level, board` | The native API level (`INKY_API`) and board variant. Check it before using a function newer than your oldest supported firmware. |
| `sys.update() -> table` | Update status, the same as `GET /api/update` ([UPDATES.md](UPDATES.md#api)). |
| `sys.install(zip, [keepOverrides]) -> ok, message` | Install a system package from the card. Call `sys.reload()` to start it (on trial). |
| `sys.flash(bin, [sha256]) -> ok, err` | Write a firmware image from the card into the spare slot; inky restarts into it about 1.5 s later (on trial). |
| `sys.rollback("system" \| "factory" \| "firmware") -> ok, message` | Go back; reloads the scripts, or restarts for firmware. |

## net

| Function | |
|---|---|
| `net.status() -> {on, ip, code, ap, ssid, paired}` | The phone API server. `code` is the pairing code. |
| `net.serve([on=true]) -> ok` | Start or stop Wi-Fi and the phone API. |
| `net.wifi(ssid, [password])` | Save Wi-Fi credentials. |
| `net.get(url, [maxBytes=512K]) -> body, status` or `nil, code` | Blocking HTTP(S) GET. The device must be online. |
| `net.fetch(url, path, [sha256]) -> id` | Download in the background into a file on the card (any size). At most two at once. |
| `net.job(id) -> {state, got, total, code, error, sha256}` | `state` is `running`, `done` or `error`. A finished job is forgotten once read. Poll it from `tick`. |

## routes: web pages in Lua

inky's web server hands every request for `/x/…` to `inky_http(req)`, which `boot.lua` passes to `require("routes")`. `req` is `{method, path, query, body, params}`, where `params` is the query string, decoded. A handler returns `body, [status=200], [content type]`, and a table body is sent as JSON. The requests need the pairing token, like the rest of the API.

```lua
local routes = require("routes")
routes.add("GET", "/x/hello/(%w+)", function(req, who) return "hello " .. who end)
routes.add("POST", "/x/note", function(req) fs.append("notes.txt", req.body .. "\n") return {ok = true} end)
```

Patterns are Lua patterns matched against the whole path, and captures are passed after `req`. Built-in routes, used by the web console: `GET /x/routes`, `GET /x/shell`, `GET /x/decks`, `POST /x/toast`, `POST /x/home`, `POST /x/open?deck=ID`. A handler runs on the main loop, under the same watchdog as a step.

## book

`book.open(path) -> b` or `nil, err`, for EPUB, FB2, HTML, TXT/MD or text PDF on the SD card. `b:title()`, `b:chapters() -> {titles}`, `b:chapter(i) -> {{kind="h"|"p"|"rule", text=}, ...}`, `b:close()`.

---

# Shell libraries (sys/lib)

## app: the screen stack

A screen is a table with any of these:

```lua
local scr = { name = "my screen", refresh = "auto" }
function scr:enter(resumed) end          -- pushed, or returned to (resumed = true)
function scr:draw() end                  -- draw everything; register tap targets with ui.target
function scr:event(e) return true end    -- return true if handled (otherwise Home/Power do their default)
function scr:tick(now) return 1000 end   -- timed work; return ms until the next tick, or nil to stop
function scr:leave() end
```

| `app.push(scr)` · `app.pop()` · `app.replace(scr)` · `app.home()` | Navigate. Home pops one screen. |
|---|---|
| `app.redraw([mode])` | Ask for a redraw. The strongest requested mode wins: full > gray > partial > auto > fast. |
| `app.schedule(scr, ms)` | Run `scr:tick` after `ms`. |
| `app.toast(msg, [ms])` | A message at the bottom of the screen. |

An error in any of these methods replaces the screen with an error page, so the rest of the shell keeps running.

## ui

| | |
|---|---|
| `ui.W`, `ui.H` | Screen size. |
| `ui.target(x, y, w, h, id, [data])` · `ui.hit(x, y) -> id, data, t` · `ui.find(id, [data]) -> cx, cy` | Immediate-mode tap targets, registered while drawing. `hit` allows 6 px of slack. `find` is for scripted taps in tests. |
| `ui.button(x, y, w, h, label, id, [{selected=, font=, data=, radius=}])` | |
| `ui.style(name, [overrides])` | A house style: `{title, heading, body, italic, small, caption, frame, mark}`. Styles: `manuscript`, `gothic`, `terminal`, `cabinet`, `inscription`, `classic`, `plain`. |
| `ui.frame(kind, x, y, w, h)` · `ui.divider(y, [mark], [x], [w])` · `ui.dots(n, i, cx, y)` | Ornaments. |
| `ui.flow(blocks, style, box) -> pages` · `ui.drawFlow(ops, style)` · `ui.paragraphs(text)` | Paginate text blocks `{kind="h"\|"p"\|"q"\|"verse"\|"rule"\|"attr"\|"gap", text=}`. |
| `ui.lineh(font)` · `ui.center(s, y, font)` · `ui.shorten(s, n)` · `ui.clamp(v, a, b)` | |
| `ui.hash(s)` · `ui.rng(seed)` | Deterministic randomness for procedural art: `r()` → [0, 1), `r(n)` → 1..n. |

## art

`art.draw(kind, x, y, w, h, [opts])` draws procedural line art. The kinds:
- `sigil`, `moon`, `stars`, `waves`, `eye`, `tower`, `ship`, `door`, `spiral`, `radio`, `mountains`, `sun`, `figure`;
- `grid`/`numbers`, `tiles`, `roll`, `tape`;
- `wheel`, `candle`, `tree`, `key`, `hand`.

`opts.seed` varies it. The options for each kind are listed in [DECK_FORMAT.md §7](DECK_FORMAT.md). `art.moonPhase(t)` and `art.moonName(p)` give the real moon phase.

## decks, cards

- `decks.list([refresh], [all])`, `decks.load(info)`, `decks.progress(id)`: what the home page and deck viewer use. Hidden library decks are left out unless `all`.
- `decks.shelves(list)`: the decks grouped into shelves (`sys/data/shelves.json`). `decks.cardState(id)`: a deck's saved card state.
- `cards.get(type)` loads `sys/cards/<type>.lua`.
- `cards.script(src, dir)` loads a script card's module: the deck folder first, then `sys/play/`.

---

# Writing a card type or a game

A deck card is drawn by a *renderer*: `sys/cards/<type>.lua` for a card type, or a module named by a `script` card's `src`. A renderer is a table of functions, each taking `(card, ctx, ...)`:

| | |
|---|---|
| `R.layout(card, ctx) -> pages` | How many pages the card needs (default 1). Next/Prev step through them before moving to the next card. |
| `R.draw(card, ctx, page)` | Draw inside `ctx.box`, or the whole screen if `R.chrome = false`. |
| `R.event(card, ctx, e) -> true` | Taps, and buttons/swipes if you want them. Return true to keep Next/Prev from changing card. |
| `R.tick(card, ctx, now) -> ms` | Timed work. Start it with `ctx.schedule(ms)`, and return ms until the next tick, or `nil` to stop. |
| `R.enter(card, ctx)` · `R.leave(card, ctx)` | |
| `R.refresh(card, ctx) -> mode` | The refresh used when the card appears. |
| `R.chrome = false` | No header or footer: the card owns the screen. |

`ctx` gives you:

| | |
|---|---|
| `ctx.box` | `{x, y, w, h}`: where to draw. |
| `ctx.style` | Font names for this deck, group or card: `ctx.style.body`, `.title`, `.italic`, … |
| `ctx.state` | A table kept while the deck is open (game positions, draws). `ctx.save()` writes it to the card so it survives sleep and reboots. |
| `ctx.cache` | Per-card scratch, not saved. |
| `ctx.redraw(mode)` · `ctx.schedule(ms)` | Ask for a redraw (`"fast"` for game moves, `"partial"`, `"full"`); run `tick` after `ms`. |
| `ctx.next()` · `ctx.prev()` · `ctx.jump(target)` | Move in the deck. `jump` takes `"group"`, `"group:N"` (card N of that group), `"+1"`, `"-1"`, `"next-group"` or `"end"`. |
| `ctx.path(rel)` | A deck-relative path, e.g. for `gfx.image(ctx.path("img/x.ib"), ...)`. |
| `ctx.page`, `ctx.pages`, `ctx.deck`, `ctx.stack`, `ctx.card` | |

`card.args` holds the card's `args:` from the deck file.

### A minimal game

`decks/mydeck/coin.lua`, used from a deck as `src: coin.lua`:

```lua
local ui = require("ui")
local R = {}
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  gfx.text(st.side or "Tap to toss", b.x, b.y + 200, {font = ctx.style.title, align = "center", width = b.w})
  gfx.text("heads " .. (st.h or 0) .. "  ·  tails " .. (st.t or 0), b.x, b.y + 300,
           {font = ctx.style.body, align = "center", width = b.w})
  ui.target(b.x, b.y, b.w, b.h, "toss")
end
function R.event(card, ctx, e)
  if e.type == "tap" and ui.hit(e.x, e.y) == "toss" then
    local st = ctx.state
    if math.random(2) == 1 then st.side = "Heads"; st.h = (st.h or 0) + 1 else st.side = "Tails"; st.t = (st.t or 0) + 1 end
    ctx.save(); ctx.redraw("fast")
    return true
  end
end
return R
```

### Designing for e-paper

- **About one frame per second.** A `fast` refresh after each move is fine; a 30 fps animation is not. Use `tick` with 500–2000 ms.
- **Ghosting.** Many fast refreshes leave faint shadows. Ask for `"partial"` at natural pauses (a game ends, a turn ends) and `"full"` rarely.
- **Big targets.** At least 44 px, and nothing important in the outer 20 % at the left and right of the screen: taps there turn cards in the deck viewer, unless your `event` returns true first.
- **Keep state in `ctx.state`.** Call `ctx.save()` after a move that should survive sleep.

The built-in examples in `sys/play/` are: `breath`, `silence` (clock-based timers), `life`, `automaton`, `lightsout`, `slider`, `mines`, `codebreaker`, `nim` (AI reply on a tick), `draw` (shuffled card draws) and `adventurer` (dice tables).

## The console

The phone app's **Lua console** (or `POST /api/eval`) runs a chunk in the live runtime and returns what it printed. For example:

```lua
print(sys.stats())
print(log.counts())
require("app").toast("hello from the phone")
for _, l in ipairs(log.lines(0, 3)) do print(l.text) end   -- errors since boot
```
